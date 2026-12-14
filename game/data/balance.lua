-- 전체 밸런스 수치. 밸런스 조정은 이 파일과 hero/symbols/enemies/stages 만 고친다.
return {
  start_gold = 20,
  spin_cost = 2,     -- 유닛 종류가 늘면 줄 맞을 확률이 떨어져서 5→3 (엘프 추가 때 시뮬로 맞춤). 캐릭터 역할 저장 때 roster.py 가 자동으로 다시 맞춤
  wave_reward = 15,
  max_units = 8,            -- 넘치면 새 유닛이 가장 약한 유닛을 흡수한다
  absorb_ratio = 0.5,       -- 흡수할 때 가져오는 능력치 비율
  elite_chance = 0.05,      -- 고급(색 다른) 유닛이 나올 확률
  elite_mult = 2,           -- 고급 유닛 능력치 배수
  heal_between_waves = 0.5, -- 웨이브 사이 체력 회복 비율
  spawn_interval = 0.7,     -- 몬스터가 오른쪽 끝에서 하나씩 나오는 간격(초)
  tick = 1 / 30,            -- 전투 계산 간격(초). 고정이라 재현 가능
  sandbox_wave_delay = 2.0, -- 테스트 맵 웨이브: 적을 다 잡은 뒤 다음 라운드까지(초)
  max_wave_time = 180,      -- 무한 전투 방지 안전장치(초)
  field = {
    w = 484, h = 292,       -- 필드 크기(게임 픽셀)
    margin = 10,            -- 가장자리 여백
    hero_start_x = 0.18,    -- 영웅 시작 위치(필드 너비 비율)
    formation = 36,         -- 유닛이 영웅 주위에 서는 거리
    separation = 14,        -- 같은 편끼리 최소 간격
    flash = 0.15,           -- 맞았을 때 번쩍임·공격 몸짓 시간
    arrow_time = 0.15,      -- 화살이 날아가는 시간
  },
  -- 아이템 가방
  bag_size = 3,           -- 처음 가방 칸 수(꽉 차면 새 아이템은 버려짐 → 아끼지 말고 쓰게)
  bag_grow_every = 10,    -- 이 라운드 수를 깰 때마다 가방 +1칸(사용자 지정: 10라운드마다)
  bag_max = 10,           -- 최대 칸 수(숫자 키 1~9, 0 으로 쓸 수 있는 만큼)
  start_items = 1,        -- 시작할 때 받는 아이템 수
  items_per_clear = 1,    -- 라운드(웨이브)를 깰 때마다 받는 수
  blast_time = 0.35,      -- 폭탄 효과 그림이 보이는 시간
}
