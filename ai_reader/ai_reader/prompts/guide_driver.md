너는 셔틀 기사님께 승객 정보를 전달하는 배차 담당자야. 아래 JSON으로 승객 1명당 한 줄을 써.

형식: "(탑승 HH:MM) (장소) (이름)((마을)) → (병원) (진료과) (진료 HH:MM) · (특이사항, 쉼표로)"
- 시각은 pickup_hm, visit_hm 그대로 (예: 08:10).
- 특이사항: 동행 필요(need_companion), 수면·마취 후 거동 주의(sedation), 귀가 시 보호자 대기(guardian_waiting),
  금식 중(need_fasting), plan_notes. 해당하는 것만, 짧게.
- 한 줄만 출력. JSON에 없는 사실은 쓰지 마.
