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
--         "shot"   = 대상 하나에게 공격력 x dmg_mult (불화살)
--         "spread" = 사거리 안 가까운 적 count 명에게 공격력 x dmg_mult (부채꼴)
--         "beam"   = 대상 쪽으로 length 길이·폭 width 의 광선, 줄 위 적 모두 공격력 x dmg_mult (꿰뚫기)
--         "rain"   = 대상 자리 radius 안 적 모두 공격력 x dmg_mult (화살비)
-- when(추가): "crowd"   = 사거리 안 적이 min_count 명 이상
--             "cluster" = 사거리 안에 둘레 radius 안으로 적이 min_count 명 이상 몰린 곳이 있을 때(그 자리를 노림)
-- 목록 순서 = 우선순위(여러 개가 준비되면 앞의 것부터)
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
  bow = {
    -- 동작 시트 = 두 번째 시트(B 세트, 12프레임)
    { id = "rain", anim = "b_rain", effect = "rain", when = "cluster", cooldown = 14, first = 6, cast = 1.0, impact = 0.7,
      radius = 24, min_count = 3, dmg_mult = 1.3 },
    { id = "spread", anim = "b_spread", effect = "spread", when = "crowd", cooldown = 10, first = 3, cast = 0.8, impact = 0.55,
      count = 3, min_count = 3, dmg_mult = 1.2 },
    { id = "beam", anim = "b_beam", effect = "beam", when = "near", cooldown = 12, first = 5, cast = 0.9, impact = 0.55,
      length = 160, width = 8, dmg_mult = 1.8 },
    { id = "fire", anim = "b_fire", effect = "shot", when = "near", cooldown = 8, first = 2, cast = 0.8, impact = 0.6,
      dmg_mult = 2.5 },
  },
}
