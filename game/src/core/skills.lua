-- 스킬 규칙(순수 로직, love.* 안 씀). 수치는 data/skills.lua.
-- 개체에 붙는 값: sk[스킬 id] = 다시 쓸 때까지 남은 초, cast = 지금 쓰는 스킬, stun_t = 기절 남은 초, guard_t = 보호막 남은 초
-- 화면용: skill_anim(동작 시트 이름), skill_t(남은 동작 시간), skill_dur(전체 동작 시간)
local S = {}

local function d2(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return dx * dx + dy * dy
end

local function each_alive(lists, fn)
  for _, list in ipairs(lists) do
    for _, f in ipairs(list) do
      if f.hp > 0 then fn(f) end
    end
  end
end

local function nearest(e, lists)
  local best, bd
  each_alive(lists, function(f)
    local d = d2(e, f)
    if not bd or d < bd then best, bd = f, d end
  end)
  return best, bd
end

function S.list(run, e)
  return run.data.skills and run.data.skills[e.id]
end

-- 전투 시작 때(또는 처음 볼 때): 스킬마다 '처음 쓰기까지' 대기
function S.init(e, D)
  e.sk = {}
  e.cast, e.skill_t, e.skill_anim = nil, 0, nil
  local list = D.skills and D.skills[e.id]
  if list then
    for _, s in ipairs(list) do e.sk[s.id] = s.first end
  end
end

-- 시간 흐름(스킬 대기·기절·보호막)
function S.tick(e, dt)
  if e.sk then
    for k, v in pairs(e.sk) do e.sk[k] = v - dt end
  end
  if e.stun_t and e.stun_t > 0 then e.stun_t = math.max(0, e.stun_t - dt) end
  if e.guard_t and e.guard_t > 0 then e.guard_t = math.max(0, e.guard_t - dt) end
end

function S.stunned(e)
  return (e.stun_t or 0) > 0
end

-- 받는 피해 배율(보호막)
function S.taken(e)
  return (e.guard_t or 0) > 0 and (e.guard_mult or 1) or 1
end

-- 이 스킬을 지금 쓸 수 있나 → 대상(없으면 nil)
local function ready(e, s, foes, friends)
  if s.when == "near" then
    local t, dd = nearest(e, foes)
    if t and dd <= e.range * e.range then return t end
  elseif s.when == "far" then
    local t, dd = nearest(e, foes)
    if t and dd >= s.min_dist * s.min_dist and dd <= s.max_dist * s.max_dist then return t end
  elseif s.when == "hurt" then
    if not nearest(e, foes) then return nil end -- 싸울 상대가 없으면 안 씀
    local r2, hurt = s.radius * s.radius, false
    each_alive(friends, function(f)
      if d2(e, f) <= r2 and f.hp / f.maxhp < s.hp_below then hurt = true end
    end)
    if hurt then return e end
  end
  return nil
end

-- 효과가 나는 순간
local function apply(run, e, c, foes, friends, api)
  local s = c.s
  if s.effect == "slam" then
    local cx, cy = e.x + e.face * e.range * 0.5, e.y
    local r2 = s.radius * s.radius
    local hits = {}
    each_alive(foes, function(f)
      local dx, dy = f.x - cx, f.y - cy
      if dx * dx + dy * dy <= r2 then hits[#hits + 1] = f end
    end)
    for _, f in ipairs(hits) do
      api.hit(run, e, f, s.dmg_mult)
      f.stun_t = math.max(f.stun_t or 0, s.stun * (f.boss and (s.boss_stun or 1) or 1))
    end
    api.fx(run, { kind = "slam", x = cx, y = cy, r = s.radius, t = 0.4, dur = 0.4, seed = run.fx_seq or 0 })
    run.shake = math.max(run.shake or 0, run.data.feel.shake_bomb * 0.6)
  elseif s.effect == "dash" then
    local t = c.target
    api.hit(run, e, t, s.dmg_mult)
    local dx, dy = t.x - e.x, t.y - e.y
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 0.001 then dx, dy, d = e.face, 0, 1 end
    t.x, t.y = t.x + dx / d * s.knock, t.y + dy / d * s.knock
    t.stun_t = math.max(t.stun_t or 0, s.stun * (t.boss and (s.boss_stun or 1) or 1))
    run.shake = math.max(run.shake or 0, run.data.feel.shake_hurt)
  elseif s.effect == "guard" then
    local r2 = s.radius * s.radius
    each_alive(friends, function(f)
      if d2(e, f) <= r2 then
        f.guard_t = s.duration
        f.guard_mult = s.dmg_taken
      end
    end)
    api.fx(run, { kind = "guard", x = e.x, y = e.y, r = s.radius, t = 0.5, dur = 0.5 })
  end
end

-- 한 틱: 스킬을 쓰는 중이면 진행하고 true(그동안 보통 행동 안 함), 새로 쓸 수 있으면 시작하고 true, 아니면 false
-- api = { hit = function(run, a, target, mult), fx = function(run, f) } (field.lua 가 넘겨줌)
function S.update(run, e, foes, friends, dt, api)
  local list = S.list(run, e)
  if not list then return false end
  if not e.sk then S.init(e, run.data) end
  local c = e.cast
  if c then
    local s = c.s
    c.t = c.t + dt
    e.skill_t = math.max(0, s.cast - c.t)
    e.moving = false
    if s.effect == "dash" then
      local t = c.target
      if not c.done and t and t.hp > 0 then
        local dx, dy = t.x - e.x, t.y - e.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d > e.range then
          local step = math.min(d - e.range * 0.6, e.speed * s.speed_mult * dt)
          e.x, e.y = e.x + dx / d * step, e.y + dy / d * step
          e.moving = true
          d = d - step
        end
        if math.abs(dx) > 0.5 then e.face = dx > 0 and 1 or -1 end
        if d <= e.range then
          apply(run, e, c, foes, friends, api)
          c.done = true
        end
      end
    elseif not c.done and c.t >= s.cast * s.impact then
      apply(run, e, c, foes, friends, api)
      c.done = true
    end
    if c.t >= s.cast then
      e.cast, e.skill_t = nil, 0
    end
    return true
  end
  for _, s in ipairs(list) do
    if (e.sk[s.id] or 0) <= 0 then
      local t = ready(e, s, foes, friends)
      if t then
        e.cast = { s = s, t = 0, target = t }
        e.sk[s.id] = s.cooldown
        e.skill_anim, e.skill_dur, e.skill_t = s.anim, s.cast, s.cast
        if t ~= e then e.face = t.x >= e.x and 1 or -1 end
        e.moving = false
        return true
      end
    end
  end
  return false
end

return S
