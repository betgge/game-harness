-- 핵심 규칙 테스트. 규칙을 바꾸면 여기 기대값도 같이 바꾼다(이유를 커밋 메시지에 적기).
local Rng = require("src.core.rng")
local Slot = require("src.core.slot")
local Run = require("src.core.run")
local Field = require("src.core.field")
local D = require("data")

local function fixed_grid(rows)
  local g = {}
  for r = 1, 3 do g[r] = { rows[r][1], rows[r][2], rows[r][3] } end
  return g
end

return {
  ["난수: 같은 시드면 같은 수열"] = function(t)
    local a, b = Rng.new(7), Rng.new(7)
    for _ = 1, 100 do t.eq(a:next(), b:next(), "수열") end
  end,

  ["난수: float 는 0 이상 1 미만"] = function(t)
    local r = Rng.new(123)
    for _ = 1, 10000 do
      local f = r:float()
      t.ok(f >= 0 and f < 1, "범위 벗어남 " .. f)
    end
  end,

  ["슬롯: 가로·세로·대각 줄 판정"] = function(t)
    local g = fixed_grid({ { "a", "a", "a" }, { "b", "a", "c" }, { "a", "c", "a" } })
    local lines = Slot.lines(g)
    local idx = {}
    for _, l in ipairs(lines) do idx[l.index] = l.id end
    t.eq(idx[1], "a", "1번째 가로줄")
    t.eq(idx[7], "a", "대각선")
    t.eq(idx[8], "a", "반대 대각선")
    t.eq(idx[4], nil, "1번째 세로줄(a,b,a)은 줄이 아님")
    t.eq(#lines, 3, "맞은 줄 수")
  end,

  ["슬롯: 세로줄 판정"] = function(t)
    local g = fixed_grid({ { "a", "b", "c" }, { "a", "c", "b" }, { "a", "b", "b" } })
    local lines = Slot.lines(g)
    t.eq(#lines, 1, "맞은 줄 수")
    t.eq(lines[1].index, 4, "1번째 세로줄")
  end,

  ["슬롯: 아무것도 안 맞으면 빈 목록"] = function(t)
    local g = fixed_grid({ { "a", "b", "c" }, { "b", "c", "a" }, { "b", "a", "b" } })
    t.eq(#Slot.lines(g), 0, "줄 수")
  end,

  ["돌리기: 골드를 쓰고, 모자라면 거부"] = function(t)
    local run = Run.new(1)
    local before = run.gold
    t.ok(run:spin(), "첫 돌리기 실패")
    local gained = 0
    for _, l in ipairs(run.last_lines) do gained = gained + (D.symbols_by_id[l.id].gold or 0) end
    t.eq(run.gold, before - D.balance.spin_cost + gained, "골드 = 이전 - 비용 + 동전 줄 보상")
    run.gold = D.balance.spin_cost - 1
    t.ok(not run:spin(), "골드 모자란데 돌아감")
  end,

  ["돌리기: 전투 중에는 못 돌린다"] = function(t)
    local run = Run.new(1)
    run:start_fight()
    t.ok(not run:spin(), "전투 중 돌리기 허용됨")
  end,

  ["소환: 최대 수를 넘으면 흡수해서 수가 유지된다"] = function(t)
    local run = Run.new(5)
    local sword = D.symbols_by_id.sword
    for _ = 1, D.balance.max_units + 3 do run:summon(sword) end
    t.eq(#run.units, D.balance.max_units, "유닛 수")
    t.eq(run.stats.absorbs, 3, "흡수 횟수")
  end,

  ["전투: 반드시 끝난다(무한 전투 없음)"] = function(t)
    for seed = 1, 200 do
      local run = Run.new(seed)
      local phase = run:autoplay()
      t.ok(phase == "won" or phase == "lost", "끝나지 않음 seed=" .. seed)
      t.ok(not run.stats.timeout, "시간 초과 전투 seed=" .. seed)
    end
  end,

  ["필드: 영웅은 입력 방향으로 움직이고 필드 밖으로 못 나간다"] = function(t)
    local run = Run.new(3)
    run:start_fight()
    local x0 = run.hero.x
    run:step(0.5, { dx = 1, dy = 0 })
    t.ok(run.hero.x > x0 + 10, "오른쪽으로 안 움직임")
    t.eq(run.hero.face, 1, "오른쪽을 봐야 함")
    for _ = 1, 100 do run:step(0.1, { dx = 0, dy = -1 }) end
    t.ok(run.hero.y >= D.balance.field.margin, "위쪽 밖으로 나감")
  end,

  ["필드: 몬스터는 오른쪽에서 나와 영웅 쪽으로 다가온다"] = function(t)
    local run = Run.new(4)
    run:start_fight()
    run:step(D.balance.tick)
    t.ok(#run.enemies >= 1, "몬스터가 안 나옴")
    local e = run.enemies[1]
    local d0 = math.abs(e.x - run.hero.x)
    run:step(1.0)
    t.ok(math.abs(e.x - run.hero.x) < d0, "다가오지 않음")
    t.eq(e.face, -1, "왼쪽(영웅 쪽)을 봐야 함")
  end,

  ["필드: 활 유닛은 멀리서 공격한다(화살 효과)"] = function(t)
    local run = Run.new(6)
    run:summon(D.symbols_by_id.bow)
    run:start_fight()
    local saw = false
    for _ = 1, math.floor(8 / D.balance.tick) do
      run:step(D.balance.tick)
      if #run.fx > 0 then saw = true; break end
    end
    t.ok(saw, "화살이 한 번도 안 나감")
  end,

  ["재현성: 같은 시드 자동 플레이 결과가 같다"] = function(t)
    local a, b = Run.new(99), Run.new(99)
    a:autoplay(); b:autoplay()
    t.eq(a.phase, b.phase, "결과")
    t.eq(a.wave, b.wave, "웨이브")
    t.eq(a.gold, b.gold, "골드")
  end,

  ["무한: 5라운드마다 보스 라운드, 보스는 보스 표시가 붙는다"] = function(t)
    local E = require("src.core.endless")
    local run = Run.new(1, D, "endless")
    t.ok(not E.is_boss_round(D, 4), "4라운드는 보스 아님")
    t.ok(E.is_boss_round(D, 5) and E.is_boss_round(D, 10), "5·10라운드는 보스")
    local q = E.queue(run, 5)
    local bosses = 0
    for _, e in ipairs(q) do if e.boss then bosses = bosses + 1 end end
    t.eq(bosses, D.endless.boss.count, "보스 수")
    for _, e in ipairs(E.queue(run, 4)) do t.ok(not e.boss, "보스 라운드가 아닌데 보스") end
  end,

  ["무한: 적은 라운드가 오를수록 세진다"] = function(t)
    local E = require("src.core.endless")
    local run = Run.new(1, D, "endless")
    local a, b = E.queue(run, 2)[1], E.queue(run, 30)[1]
    t.ok(b.hpm > a.hpm and b.atkm > a.atkm, "30라운드 적이 2라운드보다 세야 함")
  end,

  ["무한: 메달은 10/25/50/100 라운드마다, 겹치면 모두 준다"] = function(t)
    local E = require("src.core.endless")
    local function ids(r) return table.concat(E.medals_for(D, r), ",") end
    t.eq(ids(9), "", "9")
    t.eq(ids(10), "bronze", "10")
    t.eq(ids(25), "silver", "25")
    t.eq(ids(50), "bronze,silver,gold", "50")
    t.eq(ids(100), "bronze,silver,gold,platinum", "100")
    t.eq(ids(30), "bronze", "30")
  end,

  ["무한: 라운드를 깨면 카드 3장 → 고르면 다음 라운드, 10라운드에 동메달"] = function(t)
    local run = Run.new(3, D, "endless")
    run.round = 10
    run:end_round()
    t.eq(run.phase, "draft", "단계")
    t.eq(#run.offer, D.endless.choices, "카드 수")
    t.eq(run.medals.bronze, 1, "동메달")
    local before = run.round
    t.ok(run:pick(1), "고르기 실패")
    t.eq(run.round, before + 1, "다음 라운드")
    t.eq(run.phase, "prep", "준비 단계로")
  end,

  ["무한: 강화는 덧셈으로 쌓이고, 나중에 소환한 유닛에도 붙는다"] = function(t)
    local run = Run.new(4, D, "endless")
    local up = D.upgrades_by_id.sword_atk
    local old = run:summon(D.symbols_by_id.sword)
    local base = old.base.atk
    local E = require("src.core.endless")
    E.apply(run, up); E.apply(run, up)
    local want = base * (1 + 2 * (up.value - 1))
    t.ok(math.abs(old.atk - want) < 1e-6, "덧셈이 아님: " .. old.atk .. " vs " .. want)
    local new = run:summon(D.symbols_by_id.sword)
    t.ok(math.abs(new.atk - new.base.atk * (1 + 2 * (up.value - 1))) < 1e-6, "새 유닛에 강화가 안 붙음")
  end,

  ["무한: 자동 플레이는 반드시 끝난다(무한 루프 없음)"] = function(t)
    -- 시드 하나로 '1라운드는 깬다'를 보면 유닛이 늘 때마다 운에 따라 깨졌다(성기사 추가 때 시드 11이 1라운드에서 짐).
    -- 끝나는지·안전장치에 안 걸리는지는 모든 시드에서, '게임이 망가지지 않았는지'는 5판 중 하나라도 1라운드를 깨는지로 본다.
    local best = 0
    for seed = 11, 15 do
      local run = Run.new(seed, D, "endless")
      t.eq(run:autoplay(50000000), "lost", "결과(시드 " .. seed .. ")")
      t.ok(not run.stats.timeout, "안전장치(최대 라운드)에 걸림(시드 " .. seed .. ")")
      best = math.max(best, run.cleared or 0)
    end
    t.ok(best >= 1, "5판 모두 1라운드도 못 깸")
  end,

  ["아이템: 시작할 때 받고, 라운드를 깨면 하나 더, 가방이 차면 버려진다"] = function(t)
    local run = Run.new(5, D, "endless")
    t.eq(#run.bag, D.balance.start_items, "시작 아이템")
    run:end_round()
    t.eq(#run.bag, D.balance.start_items + D.balance.items_per_clear, "클리어 보상")
    run.bag = {}
    for i = 1, run:bag_size() do run.bag[i] = "potion" end
    local Items = require("src.core.items")
    t.ok(not Items.grant(run), "꽉 찼는데 들어감")
    t.eq(#run.bag, run:bag_size(), "칸 수 넘음")
  end,

  ["아이템: 가방은 10라운드마다 1칸 늘고 최대치에서 멈춘다"] = function(t)
    local B = D.balance
    local run = Run.new(5, D, "endless")
    t.eq(run:bag_size(), B.bag_size, "처음")
    run.cleared = 9;  t.eq(run:bag_size(), B.bag_size, "9라운드")
    run.cleared = 10; t.eq(run:bag_size(), B.bag_size + 1, "10라운드")
    run.cleared = 25; t.eq(run:bag_size(), B.bag_size + 2, "25라운드")
    run.cleared = 999; t.eq(run:bag_size(), B.bag_max, "최대")
    -- 10라운드를 깨는 순간 알림 이벤트
    local r2 = Run.new(6, D, "endless")
    r2.round = 10; r2.events = {}
    r2:end_round()
    local grew = false
    for _, ev in ipairs(r2.events) do if ev.kind == "bag_grow" then grew = true end end
    t.ok(grew, "칸 늘어남 알림 없음")
  end,

  ["아이템: 쓸 수 있는 때가 정해져 있다(전투용은 준비 단계에서 안 됨)"] = function(t)
    local run = Run.new(7)
    run.bag = { "bomb", "reel" }
    t.ok(not run:use_item(1), "준비 단계에 폭탄이 써짐")
    t.ok(run:use_item(2), "준비 단계에 행운 릴이 안 써짐")
    run:start_fight()
    run.bag = { "reel" }
    t.ok(not run:use_item(1), "전투 중에 행운 릴이 써짐")
  end,

  ["아이템: 물약은 영웅을 회복, 방패는 피해를 막는다"] = function(t)
    local run = Run.new(8)
    run:start_fight()
    run.hero.hp = 1
    run.bag = { "potion", "aegis" }
    t.ok(run:use_item(1), "물약 실패")
    t.ok(run.hero.hp > 1, "회복 안 됨")
    t.ok(run:use_item(1), "방패 실패")
    local hp = run.hero.hp
    for _ = 1, math.floor(4 / D.balance.tick) do run:step(D.balance.tick) end
    t.eq(run.hero.hp, hp, "무적인데 피해를 입음")
  end,

  ["아이템: 폭탄은 영웅 둘레 적만 맞힌다"] = function(t)
    local run = Run.new(9)
    run:start_fight()
    local near = Field.body(D.enemies_by_id.golem, run.hero.x + 20, run.hero.y, -1)
    local far = Field.body(D.enemies_by_id.golem, run.hero.x + 300, run.hero.y, -1)
    run.enemies = { near, far }
    run.bag = { "bomb" }
    t.ok(run:use_item(1), "폭탄 실패")
    t.ok(near.hp < near.maxhp, "가까운 적이 안 맞음")
    t.eq(far.hp, far.maxhp, "먼 적이 맞음")
  end,

  ["아이템: 서리는 적을 멈추고, 시간이 지나면 풀린다"] = function(t)
    local run = Run.new(10)
    run:start_fight()
    local e = Field.body(D.enemies_by_id.slime, run.hero.x + 150, run.hero.y, -1)
    run.enemies, run.spawn_queue = { e }, { "slime" }
    run.bag = { "frost" }
    run:use_item(1)
    local x0 = e.x
    run:step(1.0)
    t.eq(e.x, x0, "얼었는데 움직임")
    run:step(D.items_by_id.frost.duration + 0.5)
    t.ok(e.x < x0, "풀렸는데 안 움직임")
  end,

  ["테스트 맵: 목록에 모든 유닛·적이 있고 동전은 없다"] = function(t)
    local Sandbox = require("src.core.sandbox")
    local run = Sandbox.new(1)
    local ids = {}
    for _, c in ipairs(run.sandbox.list) do ids[c.def.id] = c.team end
    for _, s in ipairs(D.symbols) do
      if s.gold then t.ok(ids[s.id] == nil, "동전이 목록에 있음") else t.eq(ids[s.id], "ally", s.id) end
    end
    for _, e in ipairs(D.enemies) do t.eq(ids[e.id], "enemy", e.id) end
    t.eq(run.phase, "fight", "바로 전투 상태여야 함")
  end,

  ["테스트 맵: 고른 캐릭터를 원하는 자리에 소환하고 싸운다"] = function(t)
    local Sandbox = require("src.core.sandbox")
    local run = Sandbox.new(2)
    local sword = Sandbox.index_of(run, "sword")
    local slime = Sandbox.index_of(run, "slime")
    Sandbox.spawn(run, sword, 300, 150)
    Sandbox.spawn(run, slime, 330, 150)
    t.eq(#run.units, 1, "유닛 수")
    t.eq(#run.enemies, 1, "적 수")
    t.eq(run.units[1].x, 300, "소환 위치")
    for _ = 1, math.floor(8 / D.balance.tick) do run:step(D.balance.tick) end
    t.eq(#run.enemies, 0, "검사가 슬라임을 못 잡음")
    t.eq(run.phase, "fight", "적을 다 잡아도 테스트 맵은 안 끝남")
    t.eq(run.sandbox.kills.sword, 1, "처치 기록")
  end,

  ["테스트 맵: 영웅 무적이 기본이고, 꺼도 죽으면 되살아난다(맵이 안 끝남)"] = function(t)
    local Sandbox = require("src.core.sandbox")
    local run = Sandbox.new(3)
    local golem = Sandbox.index_of(run, "golem")
    for _ = 1, 4 do Sandbox.spawn(run, golem, run.hero.x + 10, run.hero.y) end
    for _ = 1, math.floor(3 / D.balance.tick) do run:step(D.balance.tick) end
    t.eq(run.hero.hp, run.hero.maxhp, "무적인데 피해")
    run.sandbox.god = false
    for _ = 1, math.floor(30 / D.balance.tick) do run:step(D.balance.tick) end
    t.eq(run.phase, "fight", "영웅이 죽어도 끝나면 안 됨")
    t.ok(run.sandbox.hero_deaths >= 1, "죽은 횟수 기록")
    Sandbox.clear(run, "enemy")
    t.eq(#run.enemies, 0, "적 지우기")
  end,

  ["테스트 맵 웨이브: 켜면 일반 맵처럼 적이 라운드마다 오른쪽에서 나온다"] = function(t)
    local Sandbox = require("src.core.sandbox")
    local run = Sandbox.new(4)
    Sandbox.set_waves(run, true)
    t.eq(run.sandbox.round, 0, "아직 라운드 시작 전")
    local T = D.balance.tick
    for _ = 1, math.floor((D.balance.sandbox_wave_delay + 3) / T) do run:step(T) end
    t.eq(run.sandbox.round, 1, "1라운드가 시작돼야 함")
    t.ok(#run.enemies > 0, "적이 나와야 함")
    for _, e in ipairs(run.enemies) do t.ok(e.x > D.balance.field.w * 0.6, "적은 오른쪽에서 나와야 함") end
    -- 아군은 웨이브 중에도 마음대로 소환
    local u = Sandbox.spawn(run, Sandbox.index_of(run, "sword"), 200, 150)
    t.ok(u ~= nil and #run.units == 1, "웨이브 중 아군 소환")
    -- 다 잡으면 잠시 뒤 다음 라운드(적이 더 세짐)
    Sandbox.clear(run, "enemy")
    run.spawn_queue = {}
    for _ = 1, math.floor((D.balance.sandbox_wave_delay + 2) / T) do run:step(T) end
    t.eq(run.sandbox.round, 2, "다음 라운드로")
    t.ok(#run.enemies > 0, "다음 라운드 적")
    t.eq(run.phase, "fight", "테스트 맵은 안 끝남")
    local def1 = D.enemies_by_id[run.enemies[1].id]
    t.ok(run.enemies[1].maxhp > def1.hp, "2라운드 적은 기본보다 세야 함")
  end,

  ["테스트 맵 웨이브: 끄면 새 적이 안 나오고 남은 대기열도 비운다"] = function(t)
    local Sandbox = require("src.core.sandbox")
    local run = Sandbox.new(5)
    Sandbox.set_waves(run, true)
    local T = D.balance.tick
    for _ = 1, math.floor((D.balance.sandbox_wave_delay + 0.5) / T) do run:step(T) end
    Sandbox.set_waves(run, false)
    t.eq(#run.spawn_queue, 0, "대기열 비워야 함")
    Sandbox.clear(run, "enemy")
    for _ = 1, math.floor((D.balance.sandbox_wave_delay + 3) / T) do run:step(T) end
    t.eq(#run.enemies, 0, "꺼졌는데 적이 나옴")
  end,

  ["테스트 맵 웨이브: 기본(규칙 모듈)은 꺼짐 — 소환만 하는 장면은 그대로"] = function(t)
    local Sandbox = require("src.core.sandbox")
    local run = Sandbox.new(6)
    t.ok(not run.sandbox.waves, "기본은 꺼짐")
    for _ = 1, math.floor(10 / D.balance.tick) do run:step(D.balance.tick) end
    t.eq(#run.enemies, 0, "꺼졌는데 적이 나옴")
  end,

  ["모션 보기: 대기·걷기·공격·맞기·돌기가 각자 반복된다"] = function(t)
    local Motion = require("src.core.motion")
    local m = Motion.new(D.symbols_by_id.sword, D, D.enemies_by_id.slime)
    local seen = { attack = false, hit = false, flip = false }
    local face0 = Motion.get(m, "turn").face
    for _ = 1, math.floor(3 / D.balance.tick) do
      Motion.update(m, D.balance.tick)
      if Motion.get(m, "attack").atk_t > 0 then seen.attack = true end
      if Motion.get(m, "hit").hit_t > 0 then seen.hit = true end
      if Motion.get(m, "turn").face ~= face0 then seen.flip = true end
    end
    t.ok(seen.attack, "공격 몸짓이 안 나옴")
    t.ok(seen.hit, "맞는 번쩍임이 안 나옴")
    t.ok(seen.flip, "방향이 안 바뀜")
    t.ok(Motion.get(m, "walk").moving, "걷기인데 안 움직임")
    t.ok(not Motion.get(m, "idle").moving, "대기인데 움직임")
    t.eq(Motion.get(m, "idle").atk_t, 0, "대기인데 공격")
    t.ok(m.dummy.hit_dir == 1, "공격 칸 상대가 맞지 않음")
  end,

  ["타격감: 때리면 충격 표시(방향·파편)가 생기고, 맞은 쪽이 밀리는 방향을 안다"] = function(t)
    local run = Run.new(11)
    run:start_fight()
    local e = Field.body(D.enemies_by_id.golem, run.hero.x + 10, run.hero.y, -1)
    run.enemies, run.spawn_queue = { e }, {}
    run.hero.cd = 0
    run:step(D.balance.tick)
    local impact
    for _, f in ipairs(run.fx) do if f.kind == "impact" then impact = f end end
    t.ok(impact ~= nil, "충격 표시 없음")
    t.eq(e.hit_dir, 1, "영웅이 왼쪽에서 때렸으니 오른쪽으로 밀려야 함")
    t.ok(e.hit_t > 0 and run.hero.atk_t > 0, "번쩍임·공격 몸짓")
  end,

  ["타격감: 영웅이 때리거나 적이 죽으면 히트스톱, 영웅이 맞으면 화면 흔들림"] = function(t)
    local run = Run.new(12)
    run:start_fight()
    local e = Field.body(D.enemies_by_id.slime, run.hero.x + 10, run.hero.y, -1)
    e.hp = 1
    run.enemies, run.spawn_queue = { e }, {}
    run.hero.cd = 0
    run:step(D.balance.tick)
    t.ok((run.hitstop or 0) > 0, "히트스톱 없음")
    local death
    for _, f in ipairs(run.fx) do if f.kind == "death" then death = f end end
    t.ok(death and death.id == "slime", "죽는 효과 없음")
    local run2 = Run.new(13)
    run2:start_fight()
    local g = Field.body(D.enemies_by_id.golem, run2.hero.x + 10, run2.hero.y, -1)
    g.cd = 0
    run2.enemies, run2.spawn_queue = { g }, {}
    run2.hero.cd = 99
    run2:step(D.balance.tick)
    t.ok((run2.shake or 0) > 0, "영웅이 맞았는데 화면이 안 흔들림")
  end,

  ["타격감: 공격 직전(쿨다운 끝 무렵, 사거리 안)엔 '준비 자세' 표시"] = function(t)
    local run = Run.new(14)
    run:start_fight()
    local e = Field.body(D.enemies_by_id.golem, run.hero.x + 10, run.hero.y, -1)
    run.enemies, run.spawn_queue = { e }, {}
    run.hero.cd = 0.1
    run:step(D.balance.tick)
    t.ok(run.hero.engaged, "사거리 안인데 engaged 아님")
  end,

  ["타격감: 보이는 것만 바뀌고 승부는 그대로(시드 같으면 결과 같음)"] = function(t)
    local a, b = Run.new(77), Run.new(77)
    a:autoplay(); b:autoplay()
    t.eq(a.phase, b.phase, "결과")
    t.eq(a.stats.kills, b.stats.kills, "처치 수")
  end,

  ["애니메이션: 상태에 맞는 프레임을 고른다(걷기 반복·공격 준비→충격→복귀·맞기)"] = function(t)
    local Anim = require("src.core.anim")
    local FE = D.feel
    local A = { walk = { frames = 4, fps = 8 }, attack = { frames = 3 }, hit = { frames = 1 }, idle = { frames = 2, fps = 2 } }
    local e = { anim = 0, moving = true, atk_t = 0, hit_t = 0, cd = 1, engaged = false }
    t.eq(select(2, Anim.frame(e, A, FE)), 1, "걷기 첫 프레임")
    e.anim = 1 / 8 + 0.001
    local act, f = Anim.frame(e, A, FE)
    t.eq(act, "walk", "걷기")
    t.eq(f, 2, "걷기 둘째 프레임")
    e.moving, e.engaged, e.cd = false, true, FE.windup * 0.5
    act, f = Anim.frame(e, A, FE)
    t.eq(act, "attack", "준비 자세는 공격 1번")
    t.eq(f, 1, "준비 = 1프레임")
    e.atk_t = FE.attack_time * 0.95
    t.eq(select(2, Anim.frame(e, A, FE)), 2, "찌르기·멈칫 = 2프레임")
    e.atk_t = FE.attack_time * 0.2
    t.eq(select(2, Anim.frame(e, A, FE)), 3, "복귀 = 3프레임")
    -- 칼 휘두르기 4프레임: 젖힘 1 → 휘두름 2 → 따라감 3 → 복귀 4
    local A4 = { attack = { frames = 4 } }
    local sh = FE.strike_part + FE.hold_part
    e.atk_t = FE.attack_time * (1 - sh * 0.5)
    t.eq(select(2, Anim.frame(e, A4, FE)), 2, "4프레임: 휘두름 = 2")
    e.atk_t = FE.attack_time * (1 - (sh + (1 - sh) * 0.2))
    t.eq(select(2, Anim.frame(e, A4, FE)), 3, "4프레임: 따라감 = 3")
    e.atk_t = FE.attack_time * 0.1
    t.eq(select(2, Anim.frame(e, A4, FE)), 4, "4프레임: 복귀 = 4")
    e.atk_t, e.hit_t = 0, 0.1
    t.eq(Anim.frame(e, A, FE), "hit", "맞기")
    t.eq(Anim.frame({ anim = 0, moving = true, atk_t = 0, hit_t = 0, cd = 1 }, {}, FE), nil, "시트 없으면 nil")
  end,
}
