-- 스킬 규칙 테스트(방패병: 내려찍기·돌진·보호). 수치는 data/skills.lua 에서 읽는다.
local D = require("data")
local Sandbox = require("src.core.sandbox")
local Field = require("src.core.field")
local Skills = require("src.core.skills")

local T = D.balance.tick
local function steps(run, sec)
  for _ = 1, math.floor(sec / T + 0.5) do run:step(T) end
end
local function sk(id)
  for _, s in ipairs(D.skills.shield) do if s.id == id then return s end end
end
-- 방패병 하나를 (x, y)에 놓고, 고른 스킬만 바로 쓸 수 있게(나머지는 한참 뒤)
local function setup(seed, x, y, ready)
  local run = Sandbox.new(seed)
  Sandbox.spawn(run, Sandbox.index_of(run, "shield"), x, y)
  local u = run.units[1]
  Skills.init(u, run.data)
  for _, s in ipairs(D.skills.shield) do u.sk[s.id] = (s.id == ready) and 0 or 999 end
  return run, u
end
local function enemy(run, id, x, y)
  Sandbox.spawn(run, Sandbox.index_of(run, id), x, y)
  return run.enemies[#run.enemies]
end

return {
  ["스킬: 방패병 내려찍기 — 앞쪽 적 여럿을 세게 치고 기절시킨다"] = function(t)
    local s = sk("slam")
    local run, u = setup(11, 300, 150, "slam")
    local gs = { enemy(run, "golem", 316, 150), enemy(run, "golem", 318, 162), enemy(run, "golem", 318, 138) }
    local hp0 = {}
    for i, g in ipairs(gs) do hp0[i] = g.hp end
    steps(run, 0.1)
    t.eq(u.skill_anim, "slam", "내려찍기 동작 중이어야 함")
    t.ok(u.skill_t > 0, "동작 시간")
    steps(run, s.cast * s.impact + 0.05)
    for i, g in ipairs(gs) do
      t.ok(hp0[i] - g.hp >= u.atk * s.dmg_mult - 0.001, "골렘 " .. i .. " 이 내려찍기 피해를 안 받음")
      t.ok((g.stun_t or 0) > 0, "골렘 " .. i .. " 기절 안 함")
    end
  end,

  ["스킬: 기절한 적은 공격하지 못한다"] = function(t)
    local s = sk("slam")
    local run, u = setup(12, 300, 150, "slam")
    local g = enemy(run, "slime", 310, 150) -- 사거리(14) 안, 보스 아님
    g.hp, g.maxhp = 999, 999 -- 내려찍기에 죽지 않게
    g.cd = 999 -- 내려찍기 전에는 때리지 않게
    steps(run, s.cast * s.impact + 0.05)
    t.ok(g.stun_t > 0, "기절 안 함")
    g.cd = 0 -- 이제 공격할 수 있지만 기절 중
    local hp = u.hp
    steps(run, s.stun * 0.6)
    t.eq(u.hp, hp, "기절한 골렘이 때림")
  end,

  ["스킬: 보스는 기절이 짧다(boss_stun 배율)"] = function(t)
    local s = sk("slam")
    local run = setup(18, 300, 150, "slam")
    local boss = enemy(run, "golem", 310, 145)
    local norm = enemy(run, "slime", 310, 156)
    norm.hp, norm.maxhp = 999, 999
    steps(run, s.cast * s.impact + 0.04)
    t.ok(norm.stun_t > 0 and boss.stun_t > 0, "둘 다 기절해야 함")
    t.ok(boss.stun_t < norm.stun_t, "보스 기절이 더 짧아야 함")
  end,

  ["스킬: 방패병 돌진 — 멀리 있는 적에게 빠르게 달려가 치고 밀어낸다"] = function(t)
    local s = sk("dash")
    local run, u = setup(13, 200, 150, "dash")
    local g = enemy(run, "golem", 280, 150) -- 80 떨어짐(min_dist~max_dist 사이)
    g.cd = 999
    local x0, hp0 = u.x, g.hp
    steps(run, s.cast + 0.05)
    t.ok(u.x - x0 > u.speed * (s.cast + 0.05) * 2, "보통 걸음보다 훨씬 빨리 가야 함")
    t.ok(hp0 - g.hp >= u.atk * s.dmg_mult - 0.001, "돌진 피해 없음")
    t.ok(g.x - u.x >= u.range, "밀려나지 않음")
  end,

  ["스킬: 가까운 적에게는 돌진하지 않는다"] = function(t)
    local run, u = setup(14, 200, 150, "dash")
    enemy(run, "golem", 215, 150)
    steps(run, 0.2)
    t.ok(u.skill_anim ~= "dash", "가까운데 돌진함")
  end,

  ["스킬: 방패병 보호 — 다친 아군 둘레에 보호막, 받는 피해 감소"] = function(t)
    local s = sk("guard")
    local run, u = setup(15, 300, 150, "guard")
    Sandbox.spawn(run, Sandbox.index_of(run, "sword"), 312, 150)
    local ally = run.units[2]
    ally.hp = ally.maxhp * (s.hp_below * 0.5)
    enemy(run, "slime", 470, 280) -- 멀리 있는 적(스킬 조건만 보려고)
    steps(run, s.cast * s.impact + 0.05)
    t.ok((ally.guard_t or 0) > 0, "아군에게 보호막 없음")
    t.ok((u.guard_t or 0) > 0, "자기에게도 보호막")
    local g = Field.body(D.enemies_by_id.golem, ally.x + 10, ally.y, -1)
    local hp = ally.hp
    Field.hit(run, g, ally)
    t.near(hp - ally.hp, g.atk * s.dmg_taken, 0.001, "보호막이 피해를 줄여야 함")
  end,

  ["스킬: 아무도 안 다쳤으면 보호를 쓰지 않는다"] = function(t)
    local run, u = setup(16, 300, 150, "guard")
    enemy(run, "slime", 470, 280)
    steps(run, 1.0)
    t.ok((u.guard_t or 0) == 0, "괜히 보호막을 씀")
  end,

  ["스킬: 쓰고 나면 재사용 대기, 그동안 다시 안 씀"] = function(t)
    local s = sk("slam")
    local run, u = setup(17, 300, 150, "slam")
    enemy(run, "golem", 316, 150)
    steps(run, s.cast + 0.1)
    t.ok(u.sk.slam > s.cooldown - s.cast - 0.5, "대기 시간이 안 걸림")
    steps(run, 1.0)
    t.ok(u.skill_anim ~= "slam" or u.skill_t <= 0, "대기 중인데 또 씀")
  end,
}
