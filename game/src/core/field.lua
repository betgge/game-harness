-- 필드 전투(실시간). 플레이어(영웅)는 입력으로 움직이고, 소환 유닛과 몬스터는 가장 가까운 상대를 쫓아가 사거리 안에서 공격한다.
-- love.* 를 쓰지 않는다 → 테스트·시뮬레이터가 그대로 돌린다. 화면용 정보(face, moving, anim, hit_t, atk_t, fx)도 여기서 만든다.
local Field = {}
local Skills = require("src.core.skills")

local function dist2(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy
end

local function clamp(e, F)
  local m = F.margin
  if e.x < m then e.x = m elseif e.x > F.w - m then e.x = F.w - m end
  if e.y < m then e.y = m elseif e.y > F.h - m then e.y = F.h - m end
end

local function nearest(from, lists)
  local best, bd
  for _, list in ipairs(lists) do
    for _, e in ipairs(list) do
      if e.hp > 0 then
        local d = dist2(from, e)
        if not bd or d < bd then best, bd = e, d end
      end
    end
  end
  return best, bd
end

-- 전투 개체 공통 필드
local function body(def, x, y, face, mult)
  mult = mult or 1
  return {
    id = def.id, hp = def.hp * mult, maxhp = def.hp * mult, atk = def.atk * mult,
    speed = def.speed, range = def.range, cooldown = def.cooldown, ranged = def.ranged,
    x = x, y = y, face = face, cd = 0, anim = 0, hit_t = 0, atk_t = 0, moving = false,
  }
end
Field.body = body

-- queue: 적 목록(무한 모드가 만들어 줌). 없으면 스테이지 모드의 웨이브 구성
function Field.start(run, queue)
  local D, B = run.data, run.data.balance
  local F = B.field
  local h = run.hero
  h.x, h.y, h.face, h.cd, h.moving = F.w * F.hero_start_x, F.h * 0.5, 1, 0, false
  for i, u in ipairs(run.units) do
    local a = (i - 1) / math.max(1, #run.units) * math.pi * 2
    u.x = h.x + math.cos(a) * F.formation
    u.y = h.y + math.sin(a) * F.formation * 0.7
    u.cd, u.face, u.moving, u.hit_t, u.atk_t = 0, 1, false, 0, 0
    u.stun_t, u.guard_t = 0, 0
    Skills.init(u, D) -- 스킬은 전투마다 '처음 쓰기까지' 대기부터
    clamp(u, F)
  end
  run.enemies = {}
  run.spawn_queue = {}
  if queue then
    for _, q in ipairs(queue) do run.spawn_queue[#run.spawn_queue + 1] = q end
  else
    for _, g in ipairs(D.stages[run.wave].groups) do
      for _ = 1, g.count do run.spawn_queue[#run.spawn_queue + 1] = g.id end
    end
  end
  run.spawn_t = 0
  run.wave_time = 0
  run.fx = {}
end

local function spawn(run)
  local D, F = run.data, run.data.balance.field
  local q = table.remove(run.spawn_queue, 1)
  local entry = type(q) == "table" and q or { id = q }
  local def = D.enemies_by_id[entry.id]
  local y = F.margin + run.rng:float() * (F.h - F.margin * 2)
  local e = body(def, F.w - F.margin, y, -1)
  e.hp, e.maxhp, e.atk = e.hp * (entry.hpm or 1), e.maxhp * (entry.hpm or 1), e.atk * (entry.atkm or 1)
  -- 보스 표시: 무한 모드는 보스 라운드의 보스만, 스테이지 모드는 데이터의 boss 값
  if type(q) == "table" then e.boss = entry.boss else e.boss = def.boss end
  run.enemies[#run.enemies + 1] = e
end

-- 화면용 효과 하나 추가(로직은 안 읽음)
local function fx(run, f)
  run.fx[#run.fx + 1] = f
end

-- mult: 스킬 피해 배율(기본 1). 받는 쪽 보호막이 있으면 줄어든다.
local function hit(run, a, target, mult)
  local FE = run.data.feel
  local sb = run.sandbox
  local immune = target == run.hero and ((run.buffs and run.buffs.shield) or (sb and sb.god)) -- 수호 방패·테스트 맵 무적
  local dmg = a.atk * (mult or 1) * Skills.taken(target)
  if not immune then
    local alive = target.hp > 0
    target.hp = target.hp - dmg
    if sb then -- 테스트 맵: 캐릭터별 준 피해·처치 기록
      sb.dmg[a.id] = (sb.dmg[a.id] or 0) + dmg
      if alive and target.hp <= 0 then sb.kills[a.id] = (sb.kills[a.id] or 0) + 1 end
    end
  end
  a.face = target.x >= a.x and 1 or -1
  -- 타격감(화면용): 공격 몸짓, 맞은 반응·밀리는 방향, 파편, 멈춤·흔들림
  a.atk_t = FE.attack_time
  target.hit_t = FE.hit_time
  target.hit_dir = a.face
  local kill = target.hp <= 0 and not immune
  local boss = a.boss or target.boss
  -- 보스 멈칫·흔들림은 영웅이 끼었거나 보스가 때릴 때만(아군 유닛 여럿이 보스를 계속 때리면 화면이 쉬지 않고 멈춰 렉처럼 보였음)
  local boss_feel = a.boss or (target.boss and a == run.hero)
  if not a.ranged then
    fx(run, { kind = "impact", x = (a.x + target.x) / 2, y = target.y, dir = a.face, t = FE.impact_time,
      dur = FE.impact_time, n = kill and FE.sparks_kill or FE.sparks, seed = run.fx_seq or 0, big = kill or boss })
  end
  run.fx_seq = (run.fx_seq or 0) + 1
  if a == run.hero or target == run.hero or kill then
    fx(run, { kind = "number", x = target.x, y = target.y, v = math.floor(dmg + 0.5), t = FE.number_time,
      dur = FE.number_time, hurt = target == run.hero, big = kill or (mult or 1) > 1 })
  end
  local stop = 0
  if a == run.hero then stop = FE.hitstop_hero end
  if kill then stop = math.max(stop, FE.hitstop_kill) end
  if boss_feel then stop = math.max(stop, FE.hitstop_boss) end
  if stop > 0 then run.hitstop = math.max(run.hitstop or 0, stop) end
  if target == run.hero and not immune then run.shake = math.max(run.shake or 0, FE.shake_hurt) end
  if boss_feel then run.shake = math.max(run.shake or 0, FE.shake_boss) end
  if a.ranged then
    run.fx[#run.fx + 1] = { kind = "arrow", x1 = a.x, y1 = a.y, x2 = target.x, y2 = target.y, t = run.data.balance.field.arrow_time,
      dur = run.data.balance.field.arrow_time }
  end
end

Field.hit = hit
local skill_api = { hit = hit, fx = function(run, f) fx(run, f) end }

local function move_toward(e, tx, ty, dt)
  local dx, dy = tx - e.x, ty - e.y
  local d = math.sqrt(dx * dx + dy * dy)
  if d < 0.001 then return end
  local step = math.min(d, e.speed * dt)
  e.x, e.y = e.x + dx / d * step, e.y + dy / d * step
  if math.abs(dx) > 0.5 then e.face = dx > 0 and 1 or -1 end
  e.moving = true
end

local function act(run, e, foes, dt, idle_target, friends)
  e.moving = false
  e.engaged = false
  if Skills.stunned(e) then return end                                         -- 기절: 아무것도 못 함
  if Skills.update(run, e, foes, friends or {}, dt, skill_api) then return end -- 스킬 쓰는 중
  local t, d2 = nearest(e, foes)
  if not t then
    if idle_target then
      local F = run.data.balance.field
      if dist2(e, idle_target) > (F.formation * 1.4) ^ 2 then move_toward(e, idle_target.x, idle_target.y, dt) end
    end
    return
  end
  e.engaged = d2 <= e.range * e.range -- 화면용: 공격 준비 자세
  if d2 > e.range * e.range then
    move_toward(e, t.x, t.y, dt)
  elseif e.cd <= 0 then
    hit(run, e, t)
    e.cd = e.cooldown
  end
end

-- 같은 편끼리 겹치지 않게 살짝 밀어낸다
local function separate(list, F)
  local s2 = F.separation * F.separation
  for i = 1, #list do
    local a = list[i]
    for j = i + 1, #list do
      local b = list[j]
      local dx, dy = b.x - a.x, b.y - a.y
      local d2 = dx * dx + dy * dy
      if d2 < s2 then
        local d = math.sqrt(d2)
        if d < 0.001 then dx, dy, d = 1, 0, 1 end
        local push = (F.separation - d) * 0.5
        a.x, a.y = a.x - dx / d * push, a.y - dy / d * push
        b.x, b.y = b.x + dx / d * push, b.y + dy / d * push
      end
    end
  end
end

local function remove_dead(run, list, team)
  local n = 0
  for i = #list, 1, -1 do
    local e = list[i]
    if e.hp <= 0 then
      table.remove(list, i); n = n + 1
      local FE = run.data.feel
      fx(run, { kind = "death", id = e.id, team = team, x = e.x, y = e.y, face = e.face, boss = e.boss,
        t = FE.death_time, dur = FE.death_time })
    end
  end
  return n
end

local function tick_timers(e, dt, cd_mult)
  e.cd = e.cd - dt * (cd_mult or 1)
  e.hit_t = math.max(0, e.hit_t - dt)
  e.atk_t = math.max(0, e.atk_t - dt)
  e.anim = e.anim + dt
  Skills.tick(e, dt)
end

-- input: nil 이면 영웅은 제자리(자동 플레이), {dx=, dy=} 면 그 방향으로 이동
function Field.update(run, dt, input)
  local B = run.data.balance
  local F = B.field
  local h = run.hero
  run.wave_time = run.wave_time + dt

  run.spawn_t = run.spawn_t - dt
  if run.spawn_t <= 0 and #run.spawn_queue > 0 then
    spawn(run)
    run.spawn_t = B.spawn_interval
  end

  local buffs = run.buffs or {}
  local rally = buffs.rally and (run.rally_mult or 1) or 1 -- 전쟁 뿔피리: 아군 공격 속도
  local frozen = buffs.freeze ~= nil                         -- 서리 결정: 적이 멈춤
  tick_timers(h, dt, rally)
  for _, u in ipairs(run.units) do tick_timers(u, dt, rally) end
  for _, e in ipairs(run.enemies) do
    if frozen then e.hit_t = math.max(0, e.hit_t - dt) else tick_timers(e, dt) end
  end

  -- 영웅: 이동은 입력, 공격은 사거리 안 가장 가까운 적에게 자동
  h.moving = false
  if input and (input.dx ~= 0 or input.dy ~= 0) then
    local dx, dy = input.dx, input.dy
    local d = math.sqrt(dx * dx + dy * dy)
    h.x, h.y = h.x + dx / d * h.speed * dt, h.y + dy / d * h.speed * dt
    if dx ~= 0 then h.face = dx > 0 and 1 or -1 end
    h.moving = true
  end
  local t, d2 = nearest(h, { run.enemies })
  h.engaged = t ~= nil and d2 <= h.range * h.range
  if t and d2 <= h.range * h.range and h.cd <= 0 then
    hit(run, h, t)
    h.cd = h.cooldown
  end

  local friends = { run.units, { h } }
  for _, u in ipairs(run.units) do act(run, u, { run.enemies }, dt, h, friends) end
  for _, e in ipairs(run.enemies) do
    if frozen then e.moving = false else act(run, e, friends, dt, nil, { run.enemies }) end
  end

  local team = { h }
  for _, u in ipairs(run.units) do team[#team + 1] = u end
  separate(team, F)
  separate(run.enemies, F)
  clamp(h, F)
  for _, u in ipairs(run.units) do clamp(u, F) end
  for _, e in ipairs(run.enemies) do clamp(e, F) end

  run.stats.kills = run.stats.kills + remove_dead(run, run.enemies, "enemy")
  run.stats.unit_deaths = run.stats.unit_deaths + remove_dead(run, run.units, "ally")
  if run.shake and run.shake > 0 then -- 화면 흔들림은 빠르게 멎는다
    run.shake = math.max(0, run.shake - run.shake * run.data.feel.shake_decay * dt - dt)
  end

  if run.buffs then require("src.core.items").tick(run, dt) end

  for i = #run.fx, 1, -1 do
    run.fx[i].t = run.fx[i].t - dt
    if run.fx[i].t <= 0 then table.remove(run.fx, i) end
  end
end

function Field.cleared(run)
  return #run.enemies == 0 and #run.spawn_queue == 0
end

return Field
