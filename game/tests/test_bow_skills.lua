-- 궁수 스킬 테스트(불화살·부채꼴·광선·화살비). 수치는 data/skills.lua 의 bow.
local D = require("data")
local Sandbox = require("src.core.sandbox")
local Skills = require("src.core.skills")

local T = D.balance.tick
local function steps(run, sec)
  for _ = 1, math.floor(sec / T + 0.5) do run:step(T) end
end
local function sk(id)
  for _, s in ipairs(D.skills.bow) do if s.id == id then return s end end
end
-- 궁수 하나를 (x, y)에, 고른 스킬만 바로 쓸 수 있게
local function setup(seed, x, y, ready)
  local run = Sandbox.new(seed)
  Sandbox.spawn(run, Sandbox.index_of(run, "bow"), x, y)
  local u = run.units[1]
  Skills.init(u, run.data)
  for _, s in ipairs(D.skills.bow) do u.sk[s.id] = (s.id == ready) and 0 or 999 end
  return run, u
end
-- 맞기만 하는 과녁(골렘: 체력 많음, 안 때리고 안 움직임)
local function dummy(run, x, y)
  Sandbox.spawn(run, Sandbox.index_of(run, "golem"), x, y)
  local g = run.enemies[#run.enemies]
  g.cd, g.speed = 999, 0
  return g
end

return {
  ["궁수 스킬: 불화살 — 사거리 안 한 명에게 큰 피해"] = function(t)
    local s = sk("fire")
    local run, u = setup(21, 200, 150, "fire")
    local g = dummy(run, 280, 150)
    local hp0 = g.hp
    steps(run, 0.1)
    t.eq(u.skill_anim, s.anim, "불화살 동작 중이어야 함")
    steps(run, s.cast * s.impact + 0.05)
    t.ok(hp0 - g.hp >= u.atk * s.dmg_mult - 0.001, "불화살 피해가 모자람")
  end,

  ["궁수 스킬: 부채꼴 — 적이 min_count 명 이상이면 가까운 count 명을 동시에"] = function(t)
    local s = sk("spread")
    local run, u = setup(22, 200, 150, "spread")
    local gs = {}
    for k = 1, s.min_count do gs[k] = dummy(run, 270, 150 + (k - 2) * 30) end
    local hp0 = {}
    for i, g in ipairs(gs) do hp0[i] = g.hp end
    steps(run, s.cast * s.impact + 0.1)
    local hit = 0
    for i, g in ipairs(gs) do if hp0[i] - g.hp >= u.atk * s.dmg_mult - 0.001 then hit = hit + 1 end end
    t.eq(hit, math.min(s.count, s.min_count), "부채꼴에 맞은 수")
  end,

  ["궁수 스킬: 부채꼴 — 적이 적으면 안 쓴다"] = function(t)
    local s = sk("spread")
    local run, u = setup(23, 200, 150, "spread")
    for k = 1, s.min_count - 1 do dummy(run, 270, 150 + k * 20) end
    steps(run, 0.2)
    t.ok(u.cast == nil, "적이 모자란데 부채꼴을 씀")
  end,

  ["궁수 스킬: 광선 — 한 줄 위의 적을 모두 꿰뚫고, 줄 밖은 안 맞는다"] = function(t)
    local s = sk("beam")
    local run, u = setup(24, 150, 150, "beam")
    local a = dummy(run, 220, 150)
    local b = dummy(run, 260, 152)
    local off = dummy(run, 225, 150 + s.width + 25)
    local ha, hb, ho = a.hp, b.hp, off.hp
    steps(run, s.cast * s.impact + 0.05)
    t.ok(ha - a.hp >= u.atk * s.dmg_mult - 0.001, "앞 적이 안 맞음")
    t.ok(hb - b.hp >= u.atk * s.dmg_mult - 0.001, "뒤 적이 안 맞음(꿰뚫기)")
    t.ok(ho - off.hp < u.atk * s.dmg_mult - 0.001, "줄 밖 적이 광선에 맞음")
  end,

  ["궁수 스킬: 화살비 — 적이 몰린 곳에 범위 피해, 떨어진 적은 안 맞는다"] = function(t)
    local s = sk("rain")
    local run, u = setup(25, 150, 150, "rain")
    local pack = {}
    for k = 1, s.min_count do pack[k] = dummy(run, 240 + (k % 2) * 8, 140 + k * 5) end
    local far = dummy(run, 200, 150 - s.radius - 40) -- 사거리 안이지만 무리에서 떨어짐
    local hp0 = {}
    for i, g in ipairs(pack) do hp0[i] = g.hp end
    local hf = far.hp
    steps(run, s.cast * s.impact + 0.05)
    for i, g in ipairs(pack) do t.ok(hp0[i] - g.hp >= u.atk * s.dmg_mult - 0.001, "무리 " .. i .. " 이 안 맞음") end
    t.ok(hf - far.hp < u.atk * s.dmg_mult - 0.001, "떨어진 적이 화살비에 맞음")
  end,

  ["궁수 스킬: 적이 몰려 있으면 화살비가 먼저(목록 순서 = 우선순위)"] = function(t)
    local s = sk("rain")
    local run = Sandbox.new(26)
    Sandbox.spawn(run, Sandbox.index_of(run, "bow"), 150, 150)
    local u = run.units[1]
    Skills.init(u, run.data)
    for _, x in ipairs(D.skills.bow) do u.sk[x.id] = 0 end
    for k = 1, s.min_count do dummy(run, 240, 140 + k * 5) end
    steps(run, 0.1)
    t.eq(u.skill_anim, s.anim, "화살비가 먼저 나와야 함")
  end,
}
