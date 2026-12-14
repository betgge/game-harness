-- 무한 모드: 죽을 때까지 라운드가 올라간다. 라운드를 깰 때마다 강화 카드 3장 중 1장을 골라 빌드를 만든다.
-- 밸런스는 이 파일과 upgrades.lua 만 고친다. 바꾸면 python tools/dev.py sim --endless 로 전후 비교.
return {
  start_gold = 20,
  round_reward = 14,          -- 라운드를 깨면 받는 골드
  reward_growth = 0.6,        -- 라운드마다 보상이 이만큼 늘어남
  heal_between_rounds = 0.35, -- 라운드 사이 회복 비율
  -- 적 수: base + 라운드 x per_round (최대 max) — 많이 늘리기보다 세지게
  enemy_count = { base = 5, per_round = 0.7, max = 18 },
  -- 적 능력치 배수: 1 + k x growth + k² x growth2  (k = 라운드-1). 2차 항 때문에 뒤로 갈수록 가파름
  hp_growth = 0.07, hp_growth2 = 0.001,
  atk_growth = 0.04, atk_growth2 = 0.0006,
  -- 라운드별 나오는 적 종류(가중치). from_round 부터 나옴
  pool = {
    { id = "slime", weight = 5, from_round = 1 },
    { id = "bat",   weight = 4, from_round = 2 },
    { id = "golem", weight = 1, from_round = 8 },
  },
  boss_every = 5,             -- 5라운드마다 보스 라운드
  boss = { id = "golem", count = 1, extra_every = 20, hp_mult = 2.2, atk_mult = 1.4, minions = 0.5 },
  -- 메달: every 라운드를 깰 때마다. 여러 개가 겹치면 모두 준다(50라운드 = 동+은+금)
  medals = {
    { id = "bronze",   name = "BRONZE",   every = 10,  color = { 0.80, 0.50, 0.30 } },
    { id = "silver",   name = "SILVER",   every = 25,  color = { 0.78, 0.80, 0.86 } },
    { id = "gold",     name = "GOLD",     every = 50,  color = { 0.98, 0.80, 0.30 } },
    { id = "platinum", name = "PLATINUM", every = 100, color = { 0.70, 0.95, 1.00 } },
  },
  choices = 3,                -- 강화 카드 몇 장 중에서 고르나
  max_rounds = 400,           -- 안전장치(시뮬레이터 무한 루프 방지)
}
