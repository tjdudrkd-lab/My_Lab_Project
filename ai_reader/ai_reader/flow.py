"""진료 후 흐름: after_visit(receipt_text, reservation_id=... 또는 user_id=...)

  영수증 판독 (A read_receipt)
    → 진료 확인: 예약과 병원·진료일이 맞는지 보고 reservations에 visited 표시
    → 귀가 확정: 수납 시각으로 D service.receipt() → B confirm_return() (귀가 회차 확정/변경, 바뀐 사람 안내문 다시)
    → 다음 외래가 있으면 예약 자동 등록 (D의 to_reservation + 중복·거점 검사를 그대로 사용)

자동 등록은 판독이 "정상"이고 예약 확인에 문제가 없을 때만 해요. 아니면 issues에 남기고 운영자가 확인해요.
같은 날 같은 병원 예약이 이미 있으면 새로 만들지 않아요.
"""

from __future__ import annotations

from datetime import date, datetime

from . import backend_bridge as bridge
from .abuse import mismatch_reason, record
from .receipt import read_receipt


def after_visit(receipt_text: str, reservation_id: str | None = None, user_id: str | None = None,
                done_time: str | None = None, today: date | None = None, use_llm: bool = True) -> dict:
    """
    reservation_id: 이번 진료 예약 번호 (앱에서 사진 올릴 때 알 수 있으면)
    user_id:        예약 번호를 모르면 어르신 id로 찾아요 (같은 날 같은 병원 예약)
    done_time:      영수증에 수납 시각이 없을 때 앱이 대신 넣는 시각 (사진 올린 시각 등)

    돌려주는 보고서
    {"status": "정상" | "확인 필요", "receipt": read_receipt 결과,
     "reservation_id", "visit_confirmed": bool,
     "return": B confirm_return 결과 요약 또는 None,
     "next_reservation": 새 예약 또는 None, "actions": [...], "issues": [...],
     "abuse": 영수증 불일치 기록 상태 (기록했을 때만)}
    """
    svc, st = bridge.service(), bridge.store()
    today = today or date.today()
    r = read_receipt(receipt_text, today=today, use_llm=use_llm)
    rep = {"status": "정상", "receipt": r, "reservation_id": None, "visit_confirmed": False,
           "return": None, "next_reservation": None, "actions": [], "issues": list(r["issues"])}

    # 1) 이번 진료 예약 찾기
    res = None
    if reservation_id:
        res = st.get("reservations", reservation_id)
        if res is None:
            rep["issues"].append(f"없는 예약 번호: {reservation_id}")
        elif user_id and res.get("user_id") != user_id:
            rep["issues"].append(f"예약 {reservation_id}은 {user_id}의 예약이 아님")
            res = None
    elif user_id and r["visit_date"]:
        cands = [x for x in st.find("reservations", user_id=user_id, date=r["visit_date"])
                 if x.get("hospital") == r["hospital"] and x.get("status") != "취소"]
        res = cands[0] if len(cands) == 1 else None
        if len(cands) > 1:
            rep["issues"].append(f"같은 날 예약이 {len(cands)}건이라 어느 것인지 모름")
    if res is None and not any("예약" in i for i in rep["issues"]):
        rep["issues"].append("영수증과 맞는 예약을 찾지 못함 (예약 번호나 어르신 id 확인)")

    # 2) 진료 확인 (영수증의 진료일·병원 판독이 의심스러우면 하지 않음. 다음 예약 쪽 문제는 상관없음)
    next_only = ("다음 예약", "외래 시간 밖", "요일 불일치")
    doubtful = [i for i in r["issues"] if not i.startswith(next_only)]
    if res is not None and doubtful:
        rep["reservation_id"] = res["reservation_id"]
        rep["actions"].append("영수증 판독에 확인할 점이 있어 진료 확인·귀가 확정을 하지 않음 → 운영자 확인")
    elif res is not None:
        rid = res["reservation_id"]
        rep["reservation_id"] = rid
        if res.get("date") != r["visit_date"] or res.get("hospital") != r["hospital"]:
            rep["issues"].append(f"예약({res.get('date')} {res.get('hospital')})과 영수증"
                                 f"({r['visit_date']} {r['hospital']})이 다름")
        else:
            st.update("reservations", rid, {"visited": True, "visited_at": r["visit_date"],
                                            "receipt_read_by": r["source"],
                                            "receipt_at": datetime.now().isoformat(timespec="seconds")})
            rep["visit_confirmed"] = True
            rep["actions"].append(f"{rid} 진료 확인")

            # 3) 귀가 회차 확정 (B confirm_return ← D receipt)
            finish = r["done_time"] or done_time
            plan = svc.get_plan(res["date"])
            if not finish:
                rep["issues"].append("수납 시각이 없어 귀가 회차를 확정하지 못함 (done_time을 넣어 주세요)")
            elif plan is None:
                rep["actions"].append(f"{res['date']} 운행 계획이 없어 귀가 회차 확정은 건너뜀")
            else:
                try:
                    out = svc.receipt(res["date"], rid, finish, today=today)
                    rep["return"] = {k: out[k] for k in ("status", "before_round", "after_round", "affected", "message")}
                    rep["actions"].append(out["message"])
                    if out["status"] == "대체 수단 필요":
                        rep["issues"].append(f"{rid} 귀가 회차 없음 → 대체 귀가 수단 필요")
                except ValueError as e:  # 계획에 없는 예약 등
                    rep["issues"].append(f"귀가 회차 확정 실패: {e}")

    # 3-1) 남용 방지 ③: 영수증이 또렷한데 예약과 안 맞으면 기록 (3번이면 "이용 제한 검토" 표시)
    uid = (res or {}).get("user_id") or (None if reservation_id else user_id)
    reason = mismatch_reason(r, res)
    if uid and reason:
        status = record(uid, reason, r, rep["reservation_id"], today)
        rep["abuse"] = status
        rep["actions"].append(f"영수증 불일치 기록 ({status['count']}/{status['limit']}): {reason}")
        if status["flagged"]:
            rep["issues"].append(f"영수증 불일치 {status['count']}회 → 이용 제한 검토 (운영자 확인)")

    # 4) 다음 외래 자동 등록
    if not r["next_visit_date"]:
        rep["actions"].append("다음 예약 없음")
    elif res is None:
        rep["issues"].append("어르신을 몰라 다음 예약을 자동 등록하지 못함")
    elif r["status"] != "정상" or rep["issues"]:
        rep["actions"].append("확인할 점이 있어 다음 예약을 자동 등록하지 않음 → 운영자 확인")
    else:
        dup = [x for x in st.find("reservations", user_id=res["user_id"], date=r["next_visit_date"])
               if x.get("hospital") == r["hospital"] and x.get("status") != "취소"]
        if dup:
            rep["actions"].append(f"다음 예약({r['next_visit_date']})은 이미 {dup[0]['reservation_id']}로 등록되어 있음")
        else:
            a = {  # read_text 결과 모양으로 맞춰서 D의 to_reservation에 넘김
                "hospital": r["hospital"], "visit_date": r["next_visit_date"], "visit_time": r["next_visit_time"],
                "purpose": r["next_purpose"], "prep": [], "need_companion": False, "need_fasting": False,
                "stay_hours": None, "confidence": r["confidence"], "source": r["source"], "issues": [],
                "source_text": "",
            }
            new = svc.to_reservation(a, res["user_id"], res.get("pickup_stop"), doc_type="영수증")
            new["check_reasons"] += svc._backend_checks(new, st)
            flag = (st.get("users", res["user_id"]) or {}).get("receipt_flag")
            if flag:  # 남용 방지 ③: 표시된 어르신은 자동 등록도 운영자 확인을 거침
                new["check_reasons"].append(f"영수증 불일치 반복({flag.get('count')}회): 운영자 확인 후 확정")
            new["status"] = "확인 필요" if new["check_reasons"] else "확정"
            new.update(created_by="영수증 자동 등록", from_reservation=res["reservation_id"],
                       created_at=datetime.now().isoformat(timespec="seconds"))
            st.put("reservations", new["reservation_id"], new)
            rep["next_reservation"] = new
            rep["actions"].append(f"다음 예약 자동 등록: {new['reservation_id']} {new['date']} {new['time']} "
                                  f"[{new['status']}]")

    if rep["issues"]:
        rep["status"] = "확인 필요"
    return rep
