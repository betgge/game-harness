-- 모션 보기(테스트 맵 M 키): 캐릭터 하나의 동작을 따로따로 반복해서 보여 준다.
-- 실제 게임과 같은 그리기 함수(render 의 actor)를 쓰도록, 필드 개체와 똑같은 필드(anim·moving·cd·engaged·atk_t·hit_t·face)를 만든다.
-- 타이밍도 게임 값 그대로: 공격 간격 = 캐릭터의 cooldown, 몸짓·반응·멈춤 = data/feel.lua
-- 공격 칸에는 맞는 상대(dummy)를 세워서 '때리는 맛'을 같이 본다.
local M = {}

M.ORDER = { "idle", "walk", "attack", "hit", "turn" }
M.LABEL = { idle = "IDLE", walk = "WALK", attack = "ATTACK", hit = "HIT", turn = "TURN" }
local HIT_EVERY = 1.0  -- 맞는 모습 반복 간격(초)
local TURN_EVERY = 1.2 -- 방향 바꾸기 간격(초)

local function body(def, face)
  return { id = def.id, hp = def.hp, maxhp = def.hp, x = 0, y = 0, face = face, anim = 0, cd = 0, engaged = false,
    moving = false, atk_t = 0, hit_t = 0, boss = def.boss, ranged = def.ranged, timer = 0 }
end

-- data: require("data") (feel 수치를 쓴다). dummy_def: 공격 칸에서 맞는 상대(없으면 안 세움)
function M.new(def, data, dummy_def)
  local FE = data.feel
  local m = { def = def, FE = FE, t = 0, list = {}, fx = {}, hitstop = 0 }
  local face = def.faces or 1
  for _, k in ipairs(M.ORDER) do
    local e = body(def, face)
    e.moving = k == "walk" or k == "turn"
    m.list[k] = e
  end
  local a = m.list.attack
  a.face, a.engaged, a.cd = 1, true, def.cooldown or 1
  if dummy_def then
    m.dummy_def = dummy_def
    m.dummy = body(dummy_def, -1)
  end
  return m
end

function M.get(m, k) return m.list[k] end

function M.update(m, dt)
  local FE = m.FE
  if m.hitstop > 0 then m.hitstop = m.hitstop - dt; return end -- 히트스톱: 전부 멈칫
  m.t = m.t + dt
  for i = #m.fx, 1, -1 do
    m.fx[i].t = m.fx[i].t - dt
    if m.fx[i].t <= 0 then table.remove(m.fx, i) end
  end
  local all = {}
  for _, k in ipairs(M.ORDER) do all[#all + 1] = m.list[k] end
  if m.dummy then all[#all + 1] = m.dummy end
  for _, e in ipairs(all) do
    e.anim = e.anim + dt
    e.atk_t = math.max(0, e.atk_t - dt)
    e.hit_t = math.max(0, e.hit_t - dt)
    e.timer = e.timer + dt
  end
  local a = m.list.attack
  a.cd = a.cd - dt
  if a.cd <= 0 then
    a.cd, a.atk_t = m.def.cooldown or 1, FE.attack_time
    if m.dummy then
      m.dummy.hit_t, m.dummy.hit_dir = FE.hit_time, a.face
      if not a.ranged then
        m.fx[#m.fx + 1] = { kind = "impact", dir = a.face, t = FE.impact_time, dur = FE.impact_time,
          n = FE.sparks, seed = math.floor(m.t * 100), big = m.def.boss }
      end
    end
    m.hitstop = m.def.boss and FE.hitstop_boss or FE.hitstop_hero
  end
  local h = m.list.hit
  if h.timer >= HIT_EVERY then h.timer, h.hit_t, h.hit_dir = 0, FE.hit_time, -h.face end
  local t = m.list.turn
  if t.timer >= TURN_EVERY then t.timer, t.face = 0, -t.face end
end

return M
