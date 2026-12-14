-- 스킬: 캐릭터 id → 스킬 목록. 유닛·몬스터 누구에게나 붙일 수 있다(규칙 src/core/skills.lua).
-- 공통: anim = 동작 시트 이름(data/anims.lua, 없으면 공격 자세로), cooldown = 다시 쓰기까지(초), first = 전투 시작 후 처음 쓰기까지(초),
--       cast = 동작 시간(초, 그동안 다른 행동 안 함), impact = 효과가 나는 순간(동작 시간의 비율 0~1)
-- when: "near"  = 사거리 안에 적이 있을 때
--       "far"   = 가장 가까운 적이 min_dist~max_dist 사이일 때
--       "hurt"  = radius 안의 아군(영웅 포함, 자신 포함) 중 체력 비율이 hp_below 미만인 아군이 있을 때
-- effect: "slam"  = 앞쪽 radius 안의 적 모두에게 공격력 x dmg_mult, stun 초 동안 기절
--         "dash"  = 대상에게 speed_mult 배 속도로 돌진, 닿으면 공격력 x dmg_mult + knock 만큼 밀침 + stun
--         boss_stun = 보스는 기절 시간에 이 배율(0~1, 없으면 1) — 보스가 기절에 계속 묶이면 너무 쉬워짐
--         "guard" = radius 안의 아군에게 duration 초 동안 받는 피해 x dmg_taken
return {
  shield = {
    -- 밸런스(무한 1000판): 처음 값(피해 2.5배·기절 0.8초·7초마다)은 기절이 계속 걸려 평균 14.2→40.4라운드로 폭주 → 낮춤
    { id = "slam", anim = "slam", effect = "slam", when = "near", cooldown = 12, first = 3, cast = 0.5, impact = 0.7,
      radius = 26, dmg_mult = 1.5, stun = 0.4, boss_stun = 0.25 },
    { id = "dash", anim = "dash", effect = "dash", when = "far", cooldown = 9, first = 1, cast = 0.45, impact = 0.6,
      min_dist = 40, max_dist = 110, speed_mult = 4.5, dmg_mult = 2, knock = 14, stun = 0.3, boss_stun = 0.25 },
    { id = "guard", anim = "guard", effect = "guard", when = "hurt", cooldown = 15, first = 4, cast = 0.6, impact = 0.6,
      radius = 48, hp_below = 0.6, duration = 2.5, dmg_taken = 0.8 },
  },
}
