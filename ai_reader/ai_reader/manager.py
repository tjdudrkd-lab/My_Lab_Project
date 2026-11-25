"""AI 운영 매니저 v1 (LLM 함수 호출) - D 백엔드·B 배차와 연결된 버전

운영자: "내일 운행 계획 만들어줘"
  → get_reservations     그날 예약 모으기             (D service.list_reservations)
  → make_plan            배차                         (B make_plan ← D service.create_plan, plans/{날짜} "승인 대기")
  → make_guide           사람별 안내 문구             (A make_guide ← D service.make_guides, notifications)
  → send_notification    발송 요청 = 승인 대기열에 넣기 (notifications.send_status = "승인 대기")
  → submit_for_approval  운영자용 요약을 plans/{날짜}.manager 에 저장
운영자가 approve(날짜)를 해야만 D의 approve_plan()과 발송이 일어나요.

LLM 키가 없으면 같은 순서를 정해진 규칙대로 실행해요 (결과 형식은 같음).
LLM이 단계를 빠뜨려도 마지막에 자동으로 채우고 warnings에 남겨요.

명령줄 (ai_reader 폴더에서)
  python -m ai_reader "내일 운행 계획 만들어줘"
  python -m ai_reader --show 2026-11-20
  python -m ai_reader --approve 2026-11-20
  python -m ai_reader --reject 2026-11-20 --reason "차량 부족, 회차 조정 필요"
"""

from __future__ import annotations

import argparse
import json
import re
from collections import Counter
from datetime import date, datetime
from pathlib import Path

from . import backend_bridge as bridge
from . import config, llm
from .reader import WEEKDAYS, find_dates

PROMPT = Path(__file__).parent / "prompts" / "manager.md"
TARGETS = ("senior", "guardian", "driver")
LABEL = {"senior": "어르신", "guardian": "보호자", "driver": "기사"}
DEFAULT_CHANNEL = {"senior": "voice", "guardian": "push", "driver": "push"}

PENDING, APPROVED, REJECTED, FAILED = "승인 대기", "승인됨", "반려", "실패"

_ID = {"type": "string", "description": "예약 번호 또는 \"all\" (계획에 있는 사람 전부)"}
_TARGET = {"type": "string", "enum": ["senior", "guardian", "driver", "all"],
           "description": "senior=어르신, guardian=보호자, driver=기사, all=셋 다"}
_DATE = {"type": "string", "description": "운행 날짜 YYYY-MM-DD"}

TOOLS = [
    {"name": "get_reservations",
     "description": "그날의 외래 동행 예약을 모아요. 상태(확정/확인 필요/취소)와 확인 필요 사유, 이미 만든 계획이 있는지 알려 줘요.",
     "input_schema": {"type": "object", "properties": {"date": _DATE}, "required": ["date"]}},
    {"name": "make_plan",
     "description": "(B 담당) '확정' 예약으로 운행 계획을 만들어 승인 대기로 저장해요: 노선별 가는 편·귀가 회차, 차량 배정. "
                    "제외된 예약, 대체 수단이 필요한 사람, 차량 부족 경고도 돌려줘요. "
                    "이미 '승인됨' 계획이 있으면 운영자가 새로 만들라고 분명히 말한 경우에만 replace=true.",
     "input_schema": {"type": "object", "properties": {
         "date": _DATE, "replace": {"type": "boolean", "description": "승인된 계획을 덮어쓸지 (기본 false)"}},
         "required": ["date"]}},
    {"name": "make_guide",
     "description": "(A 담당) 계획에 있는 사람의 안내 문구를 만들어요 (어르신·보호자·기사 세 가지가 함께 만들어져요). "
                    "make_plan을 먼저 불러야 해요.",
     "input_schema": {"type": "object", "properties": {"reservation_id": _ID, "target": _TARGET},
                      "required": ["reservation_id"]}},
    {"name": "send_notification",
     "description": "(D 담당) 안내 발송을 요청해요. 지금 바로 보내지 않고 운영자 승인 대기열에 넣어요.",
     "input_schema": {"type": "object", "properties": {
         "reservation_id": _ID, "target": _TARGET,
         "channel": {"type": "string", "enum": ["push", "sms", "voice"],
                     "description": "생략하면 어르신=voice(음성), 보호자·기사=push(앱 알림)"}},
         "required": ["reservation_id", "target"]}},
    {"name": "submit_for_approval",
     "description": "작업을 마치고 운영자에게 보여 줄 요약과 함께 승인 대기로 저장해요. 마지막에 꼭 불러요.",
     "input_schema": {"type": "object", "properties": {"summary": {"type": "string"}},
                      "required": ["summary"]}},
]


def _now() -> str:
    return datetime.now().isoformat(timespec="seconds")


def _riders(plan: dict) -> list[str]:
    """계획에 들어 있는 예약 번호 (차를 타는 사람 + 대체 수단 필요한 사람), 처음 나온 순서대로"""
    ids = [rd["reservation_id"] for t in plan["trips"] for s in t["stops"] for rd in s["riders"]]
    ids += [f["reservation_id"] for f in plan.get("fallback", [])]
    return list(dict.fromkeys(ids))


class ManagerSession:
    """요청 1건 처리. 저장은 모두 D의 저장소에."""

    def __init__(self, request: str, today: date, guide_llm: bool | None = None):
        self.svc, self.st, self.stops = bridge.service(), bridge.store(), bridge.stops()
        self.today = today
        self.guide_llm = config.GUIDE_USE_LLM if guide_llm is None else guide_llm
        self.date: str | None = None
        self.plan: dict | None = None
        self.result = {"request": request, "agent": None, "date": None, "status": "작성 중",
                       "summary": "", "warnings": [], "agent_message": "", "made_on": today.isoformat(),
                       "notifications": 0, "log": []}

    # ------------------------------------------------------------ 도움 함수
    def _name(self, rid: str) -> str:
        r = self.st.get("reservations", rid) or {}
        user = self.st.get("users", r.get("user_id", "")) or {}
        return user.get("name") or r.get("user_id") or rid

    def _need_plan(self):
        if self.plan is None:
            raise RuntimeError("make_plan을 먼저 불러야 해요")
        return self.plan

    # ------------------------------------------------------------ 도구 실행
    def run_tool(self, name: str, args: dict) -> dict:
        handler = getattr(self, f"tool_{name}", None)
        if handler is None:
            result = {"error": f"없는 도구: {name}"}
        else:
            try:
                result = handler(**args)
            except TypeError as e:
                result = {"error": f"입력 오류: {e}"}
            except Exception as e:  # 도구 하나가 실패해도 매니저는 계속
                result = {"error": f"{type(e).__name__}: {e}"}
        self.result["log"].append({"tool": name, "input": args,
                                   "result": json.dumps(result, ensure_ascii=False)[:400]})
        return result

    def tool_get_reservations(self, date: str) -> dict:
        datetime.strptime(date, "%Y-%m-%d")
        self.date = self.result["date"] = date
        rows = self.svc.list_reservations(date=date)
        existing = self.svc.get_plan(date)
        return {
            "date": date, "count": len(rows), "by_status": dict(Counter(r.get("status") for r in rows)),
            "reservations": [{
                "id": r["reservation_id"], "name": self._name(r["reservation_id"]),
                "stop": self.stops.get(r.get("pickup_stop"), {}).get("name", r.get("pickup_stop")),
                "time": r.get("time"), "status": r.get("status"), "need_companion": r.get("need_companion"),
                "check_reasons": r.get("check_reasons", [])} for r in rows[:60]],
            "existing_plan": existing.get("status") if existing else None,
        }

    def tool_make_plan(self, date: str, replace: bool = False) -> dict:
        existing = self.svc.get_plan(date)
        if existing and existing.get("status") == APPROVED and not replace:
            return {"error": f"{date}에는 이미 승인된 운행 계획이 있어요. 덮어쓰지 않았어요. "
                             "운영자가 새로 만들라고 하면 replace=true로 다시 부르세요."}
        self.plan = self.svc.create_plan(date)  # B make_plan + plans/{date} "승인 대기"
        self.date = self.result["date"] = date
        p = self.plan
        return {
            "summary": {k: p["summary"].get(k) for k in ("reservations_in", "planned", "excluded", "fallback",
                                                         "outbound_trips", "return_trips", "vehicles_used",
                                                         "vehicle_shortage", "vehicles_needed",
                                                         "return_wait_avg_min")},
            "trips": [{"direction": t["direction"], "route": t["route_name"], "vehicle": t["vehicle"],
                       "round": t.get("round"), "depart": t["depart_time"], "arrive": t["arrive_time"],
                       "passengers": t["passenger_count"]} for t in p["trips"]],
            "excluded": [{"id": e["reservation_id"], "name": self._name(e["reservation_id"]), "reason": e["reason"]}
                         for e in p["excluded"]],
            "fallback": [{"id": f["reservation_id"], "name": self._name(f["reservation_id"]),
                          "direction": f["direction"], "reason": f["reason"]} for f in p.get("fallback", [])],
            "warnings": p.get("warnings", []),
        }

    def tool_make_guide(self, reservation_id: str = "all", target: str = "all") -> dict:
        self._need_plan()
        only = None if reservation_id == "all" else [reservation_id]
        if only and reservation_id not in _riders(self.plan):
            return {"error": f"계획에 없는 예약이에요: {reservation_id}"}
        made = self.svc.make_guides(self.date, only=only, today=self.today, use_llm=self.guide_llm)  # A make_guide
        example = next((m["message"] for m in made if m["target"] == "senior"), None)
        return {"made": len(made), "people": len({m["reservation_id"] for m in made}),
                "note": "어르신·보호자·기사 문구가 함께 만들어졌어요.", "example_senior": example}

    def tool_send_notification(self, reservation_id: str, target: str = "all", channel: str | None = None) -> dict:
        plan = self._need_plan()
        ids = _riders(plan) if reservation_id == "all" else [reservation_id]
        targets = list(TARGETS) if target == "all" else [target]
        queued, skipped = 0, []
        for rid in ids:
            if rid not in _riders(plan):
                skipped.append({"id": rid, "reason": "계획에 없는 예약"})
                continue
            for t in targets:
                doc_id = f"{self.date}_{rid}_{t}"
                if self.st.get("notifications", doc_id) is None:
                    self.svc.make_guides(self.date, only=[rid], today=self.today, use_llm=self.guide_llm)
                self.st.update("notifications", doc_id, {
                    "send_status": PENDING, "channel": channel or DEFAULT_CHANNEL[t], "requested_at": _now()})
                queued += 1
        return {"queued": queued, "skipped": skipped,
                "note": "승인 대기열에 넣었어요. 운영자가 승인하기 전에는 발송되지 않아요."}

    def tool_submit_for_approval(self, summary: str) -> dict:
        self.result["summary"] = summary.strip()
        return {"ok": True, "date": self.date, "note": "저장할게요. 운영자가 확인하고 승인하면 발송돼요."}

    # ------------------------------------------------------------ 마무리
    def finalize(self) -> dict:
        res, w = self.result, self.result["warnings"]
        if self.plan is None:
            res["status"] = FAILED
            res["agent_message"] = res["agent_message"] or \
                "운행 계획을 만들지 못했어요. 날짜를 넣어 다시 요청해 주세요 (예: 내일 운행 계획 만들어줘)."
            return res

        riders = _riders(self.plan)
        notes = {(n["reservation_id"], n["target"]): n for n in self.svc.list_notifications(date=self.date)}
        for rid in riders:  # LLM이 빠뜨린 안내·발송 요청 채우기
            if any((rid, t) not in notes for t in TARGETS):
                self.tool_make_guide(rid)
                w.append(f"자동 보완: {rid} 안내문")
                notes.update({(n["reservation_id"], n["target"]): n
                              for n in self.svc.list_notifications(date=self.date, reservation_id=rid)})
            for t in TARGETS:
                if notes[(rid, t)].get("send_status") != PENDING:
                    self.tool_send_notification(rid, t)
                    w.append(f"자동 보완: {rid} {LABEL[t]} 발송 요청")
        # 계획에서 빠진 사람의 예전 안내는 보내지 않기
        for (rid, t), n in notes.items():
            if rid not in riders and n.get("send_status") == PENDING:
                self.st.update("notifications", f"{self.date}_{rid}_{t}", {"send_status": "취소(계획에서 빠짐)"})

        p = self.plan
        w += p.get("warnings", [])
        w += [f"배차 제외 {e['reservation_id']} {self._name(e['reservation_id'])}: {e['reason']}" for e in p["excluded"]]
        w += [f"대체 수단 필요 {f['reservation_id']} {self._name(f['reservation_id'])}: {f['reason']}"
              for f in p.get("fallback", [])]
        res["warnings"] = list(dict.fromkeys(w))
        res["notifications"] = len(riders) * len(TARGETS)
        if not res["summary"]:
            res["summary"] = self.auto_summary()
        res["status"] = PENDING
        self.st.update("plans", self.date, {"status": PENDING, "manager": {
            k: res[k] for k in ("request", "agent", "summary", "warnings", "agent_message", "made_on", "notifications")
        } | {"at": _now(), "tools": [x["tool"] for x in res["log"]]}})
        return res

    def auto_summary(self) -> str:
        p, d = self.plan, date.fromisoformat(self.date)
        s = p["summary"]
        lines = [f"{d.month}월 {d.day}일({WEEKDAYS[d.weekday()]}) 배차 {s['planned']}명 · "
                 f"가는 편 {s['outbound_trips']}회 · 귀가 {s['return_trips']}회 · 차량 {s['vehicles_used']}대"]
        for t in p["trips"]:
            if t["direction"] == "가는편":
                lines.append(f"- {t['route_name']} {t['vehicle'] or '차량 없음'} {t['depart_time']} 출발 "
                             f"→ 병원 {t['arrive_time']} ({t['passenger_count']}명)")
        rounds = Counter(t["round"] for t in p["trips"] if t["direction"] == "오는편")
        if rounds:
            lines.append("귀가 회차: " + ", ".join(f"{r} {n}편" for r, n in sorted(rounds.items())))
        comp = [self._name(r["reservation_id"]) for r in p["reservations"]
                if r.get("need_companion") and r["reservation_id"] in _riders(p)]
        if comp:
            lines.append(f"동행 필요 {len(comp)}명: " + ", ".join(comp))
        lines.append(f"발송 대기 {self.result['notifications']}건 (승인 후 발송)")
        rest = [x for x in self.result["warnings"] if not x.startswith("자동 보완")]
        if rest:
            lines.append("확인할 점:")
            lines += [f"- {x}" for x in rest]
        return "\n".join(lines)


# ================================================================ 에이전트 실행

def _run_llm(s: ManagerSession, request: str) -> None:
    system = PROMPT.read_text(encoding="utf-8").format(
        today=s.today.isoformat(), today_weekday=WEEKDAYS[s.today.weekday()] + "요일")
    messages = [{"role": "user", "content": request}]
    for _ in range(config.MANAGER_MAX_STEPS):
        resp = llm.call_messages(system, messages, TOOLS)
        content = resp.get("content", [])
        messages.append({"role": "assistant", "content": content})
        uses = [c for c in content if c.get("type") == "tool_use"]
        text = "".join(c.get("text", "") for c in content if c.get("type") == "text").strip()
        if text:
            s.result["agent_message"] = text
        if not uses:
            return
        messages.append({"role": "user", "content": [
            {"type": "tool_result", "tool_use_id": u["id"],
             "content": json.dumps(s.run_tool(u["name"], u.get("input") or {}), ensure_ascii=False)}
            for u in uses]})
    s.result["warnings"].append(f"도구 호출이 {config.MANAGER_MAX_STEPS}번을 넘어 멈춤")


def _run_rules(s: ManagerSession, request: str) -> None:
    """LLM 없이 같은 순서를 실행 (v1은 '운행 계획 만들기' 요청만)"""
    if not re.search(r"운행|배차|계획|안내", request):
        s.result["agent_message"] = "LLM 없이 처리할 수 있는 요청은 '○○ 운행 계획 만들어줘'뿐이에요."
        return
    days = [d["date"] for d in find_dates(request, s.today) if d["date"]]
    if not days:
        s.result["agent_message"] = "몇 일 운행인지 알려 주세요 (예: 내일 운행 계획 만들어줘)."
        return
    day = days[0].isoformat()
    replace = bool(re.search(r"다시|새로", request))
    s.run_tool("get_reservations", {"date": day})
    r = s.run_tool("make_plan", {"date": day, "replace": replace})
    if "error" in r:
        s.result["agent_message"] = r["error"]
        return
    s.run_tool("make_guide", {"reservation_id": "all", "target": "all"})
    s.run_tool("send_notification", {"reservation_id": "all", "target": "all"})


def run_manager(request: str, today: date | None = None, use_llm: bool = True,
                guide_llm: bool | None = None) -> dict:
    """운영자 요청 1건 → 운행 계획 + 안내문을 승인 대기로 저장하고 결과를 돌려줌"""
    s = ManagerSession(request, today or date.today(), guide_llm)
    if use_llm and llm.available():
        s.result["agent"] = "llm"
        try:
            _run_llm(s, request)
        except llm.LLMUnavailable as e:
            s.result["warnings"].append(f"LLM 중단({e}) → 규칙대로 이어서 처리")
            s.result["agent"] = "llm+규칙"
            _run_rules(s, request)
    else:
        s.result["agent"] = "규칙"
        _run_rules(s, request)
    return s.finalize()


# ================================================================ 운영자 승인

def approve(date_str: str, operator: str = "operator", today: date | None = None) -> dict:
    """승인 → D approve_plan + 승인 대기 안내 발송 (D의 발송 함수가 있으면)"""
    svc, st = bridge.service(), bridge.store()
    today = today or date.today()
    plan = svc.get_plan(date_str)
    if plan is None:
        raise LookupError(f"{date_str} 운행 계획이 없어요")
    if plan.get("status") != PENDING:
        raise ValueError(f"승인 대기 상태가 아니에요: {plan.get('status')}")
    if date.fromisoformat(date_str) < today:
        raise ValueError(f"이미 지난 운행({date_str})이라 승인할 수 없어요")

    warnings = []
    made_on = (plan.get("manager") or {}).get("made_on")
    if made_on and made_on != today.isoformat():
        # "내일" 같은 말이 틀려지므로 승인하는 날 기준으로 문구를 다시 만들고 다시 대기열에
        channels = {(n["reservation_id"], n["target"]): n.get("channel")
                    for n in svc.list_notifications(date=date_str) if n.get("send_status") == PENDING}
        svc.make_guides(date_str, only=sorted({rid for rid, _ in channels}), today=today, use_llm=config.GUIDE_USE_LLM)
        for (rid, t), ch in channels.items():
            st.update("notifications", f"{date_str}_{rid}_{t}", {"send_status": PENDING, "channel": ch})
        warnings.append(f"{made_on}에 만든 문구를 {today}에 승인해서 다시 만들었어요")

    svc.approve_plan(date_str, operator)  # D
    send = bridge.sender()
    count = Counter()
    for n in svc.list_notifications(date=date_str):
        if n.get("send_status") != PENDING:
            continue
        doc_id = f"{date_str}_{n['reservation_id']}_{n['target']}"
        if send is None:
            st.update("notifications", doc_id, {"send_status": "승인됨-발송 기능 없음", "approved_at": _now()})
            count["발송 기능 없음"] += 1
            continue
        try:
            r = send(n)
            ok = bool(r.get("ok"))
        except Exception as e:  # 한 건 실패가 전체를 막지 않게
            r, ok = {"ok": False, "detail": str(e)}, False
        st.update("notifications", doc_id, {"sent": ok, "send_status": "보냄" if ok else "실패",
                                            "send_result": r, "approved_at": _now()})
        count["보냄" if ok else "실패"] += 1
    m = (svc.get_plan(date_str).get("manager") or {}) | {"approved_at": _now(), "send_result": dict(count)}
    st.update("plans", date_str, {"manager": m})
    return {"date": date_str, "status": APPROVED, "result": dict(count), "warnings": warnings}


def reject(date_str: str, reason: str = "", operator: str = "operator") -> dict:
    svc, st = bridge.service(), bridge.store()
    if svc.get_plan(date_str) is None:
        raise LookupError(f"{date_str} 운행 계획이 없어요")
    st.update("plans", date_str, {"status": REJECTED, "rejected_by": operator, "reject_reason": reason,
                                  "rejected_at": _now()})
    for n in svc.list_notifications(date=date_str):
        if n.get("send_status") == PENDING:
            st.update("notifications", f"{date_str}_{n['reservation_id']}_{n['target']}", {"send_status": REJECTED})
    return {"date": date_str, "status": REJECTED, "reason": reason}


# ================================================================ 명령줄

def format_result(r: dict) -> str:
    return "\n".join([f"[{r['status']}] {r.get('date')}  ({r['agent']})", f"요청: {r['request']}", "",
                      r["summary"] or r["agent_message"]])


def main():
    ap = argparse.ArgumentParser(description="AI 운영 매니저 (D 백엔드 저장소 사용)")
    ap.add_argument("request", nargs="?", help='예: "내일 운행 계획 만들어줘"')
    ap.add_argument("--today", help="기준 날짜 YYYY-MM-DD (시험용)")
    ap.add_argument("--no-llm", action="store_true")
    ap.add_argument("--show", metavar="날짜")
    ap.add_argument("--approve", metavar="날짜")
    ap.add_argument("--reject", metavar="날짜")
    ap.add_argument("--reason", default="")
    a = ap.parse_args()
    today = date.fromisoformat(a.today) if a.today else None
    svc = bridge.service()

    if a.show:
        plan = svc.get_plan(a.show) or {}
        m = plan.get("manager") or {}
        print(f"[{plan.get('status')}] {a.show}\n\n{m.get('summary', '(매니저 요약 없음)')}")
        for n in svc.list_notifications(date=a.show):
            if n.get("send_status"):
                print(f"\n--- {n['reservation_id']} {LABEL[n['target']]} ({n.get('channel')}) [{n['send_status']}]\n"
                      f"{n['message']}")
    elif a.approve:
        r = approve(a.approve, today=today)
        print(f"승인 완료: {r['result']}", *r["warnings"], sep="\n")
    elif a.reject:
        reject(a.reject, a.reason)
        print("반려했어요.")
    elif a.request:
        r = run_manager(a.request, today=today, use_llm=not a.no_llm)
        print(format_result(r))
        if r["status"] == PENDING:
            print(f"\n내용 보기: python -m ai_reader --show {r['date']}\n승인:      python -m ai_reader --approve {r['date']}")
    else:
        ap.print_help()


if __name__ == "__main__":
    main()
