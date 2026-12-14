-- 화면 그리기. 로직은 건드리지 않고 run 상태만 읽는다.
-- 화면 배치는 data/layouts.lua 에서 고른다(R.set_layout). 기본: 왼쪽 슬롯 3x3 / 오른쪽 필드.
-- 스프라이트(game/assets/sprites/<id>.png)가 있으면 그림으로, 없으면 색 네모 + 글자로 그린다.
local Slot = require("src.core.slot")
local Layouts = require("data.layouts")
local UI = require("src.ui")
local C = UI.C

local R = {}
local cache = {}
local FE = require("data.feel")

-- 모든 스프라이트를 같은 배율로 그린다 → 픽셀 한 칸 크기가 화면에서도 통일된다.
-- 그림마다 칸에 맞춰 늘리거나 줄이면 안 된다(보스는 큰 그림이 크게 나오는 게 정상).
-- 확대 배치(zoom)는 필드 전체를 정수배로 키우므로 통일은 그대로 유지된다.
R.PIXEL = 1
R.layout_name = "field"
local L = Layouts.field

function R.set_layout(name)
  if Layouts[name] then
    R.layout_name, L = name, Layouts[name]
    return true
  end
  return false
end

local function sprite(id)
  if cache[id] == nil then
    local p = "assets/sprites/" .. id .. ".png"
    if love.filesystem.getInfo(p) then
      cache[id] = love.graphics.newImage(p)
      cache[id]:setFilter("nearest", "nearest")
    else
      cache[id] = false
    end
  end
  return cache[id]
end

-- 프레임 시트: assets/sprites/<id>_<action>.png → 칸마다 quad
local Anim = require("src.core.anim")
local Anims = require("data.anims")
local sheets = {}
local function sheet(id, act, a)
  local key = id .. "_" .. act
  if sheets[key] == nil then
    local img = sprite(key)
    if img then
      local q = {}
      for i = 1, a.frames do q[i] = love.graphics.newQuad((i - 1) * a.w, 0, a.w, a.h, img:getWidth(), img:getHeight()) end
      sheets[key] = { img = img, quads = q }
    else
      sheets[key] = false
    end
  end
  return sheets[key]
end

-- 이 개체를 지금 그릴 그림: 프레임 시트가 있으면 그 칸(quad), 없으면 한 장 그림
function R.frame_of(def, e)
  local id = def.sprite or def.id
  local anims = Anims[id]
  if anims then
    local act, f = Anim.frame(e, anims, FE)
    if act then
      local sh = sheet(id, act, anims[act])
      if sh then return sh.img, sh.quads[f], anims[act].w, anims[act].h, act, f end
    end
  end
  local img = sprite(id)
  return img, nil, img and img:getWidth() or 16, img and img:getHeight() or 16
end

local function bar(x, y, w, ratio, color)
  UI.bar(x, y, w, 2, ratio, color)
end

-- 슬롯 칸 안 아이콘: 칸 아래 가운데에 맞춰 원래 크기로
local function icon(def, x, y, size)
  local img = sprite(def.sprite or def.id)
  if img then
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(img, math.floor(x + size / 2 - img:getWidth() / 2), math.floor(y + size - img:getHeight()))
  else
    love.graphics.setColor(def.color)
    love.graphics.rectangle("fill", x + 4, y + 4, size - 8, size - 8)
    UI.text(def.glyph, x, y + size / 2 - 3, C.ink, { width = size, align = "center", shadow = false })
  end
end

-- ===== 타격감(손맛): 등속도 금지 — 준비(감속해서 버팀) → 찌르기(가속) → 멈칫 → 복귀(감속) =====
-- 수치는 data/feel.lua. 여기서는 곡선만 계산한다(로직은 안 바뀜).
local function ease_in(t, p) return t ^ p end
local function ease_out(t, p) return 1 - (1 - t) ^ p end
local function smooth(t) return t * t * (3 - 2 * t) end
local function frac(x) return x - math.floor(x) end
local function rnd(seed, i) return frac(math.sin(seed * 12.9898 + i * 78.233) * 43758.5453) end
R.ease = { ease_in = ease_in, ease_out = ease_out, smooth = smooth }

-- 공격 몸짓: 앞(+)/뒤(-) 거리와 웅크림(아래로 +) 픽셀
function R.attack_pose(e)
  local back, fwd = FE.windup_px, FE.strike_px
  if e.ranged then back, fwd = 1, -(FE.windup_px + 1) end -- 활: 살짝 당겼다가 쏘는 순간 반동으로 뒤로
  if e.atk_t > 0 then
    local p = 1 - e.atk_t / FE.attack_time
    local s, h = FE.strike_part, FE.hold_part
    if p < s then return -back + (fwd + back) * ease_in(p / s, 2), 0 end -- 확 찌르기(끝으로 갈수록 빨라짐)
    if p < s + h then return fwd, 0 end                                   -- 충격 지점에서 멈칫
    local q = (p - s - h) / (1 - s - h)
    return fwd * (1 - smooth(q)), 0                                        -- 천천히 돌아옴
  end
  if e.engaged and e.cd > 0 and e.cd <= FE.windup then
    local q = math.min(1, (1 - e.cd / FE.windup) / 0.6)
    local k = ease_out(q, 3)                                               -- 빠르게 젖혔다가 그 자리에서 버팀
    return -back * k, math.floor(k + 0.5)                                  -- 웅크림 1픽셀
  end
  return 0, 0
end

-- 맞은 반응: 밀림 거리, 떨림, 색(하양 → 빨강 → 원래)
function R.hit_pose(e)
  if not e.hit_t or e.hit_t <= 0 then return 0, nil end
  local q = 1 - e.hit_t / FE.hit_time
  local kb = (e.hit_dir or -e.face) * FE.knockback_px * (1 - smooth(q))  -- 확 밀렸다가 천천히 복귀
  if e.boss then
    kb = kb * FE.boss_knock_part -- 무거운 보스는 조금만 밀리고 떨지 않음
  elseif q < FE.jitter_part then
    kb = kb + ((math.floor(e.hit_t * 60) % 2 == 0) and 1 or -1)
  end
  if q < FE.white_part then return kb, "white" end
  local t = (q - FE.white_part) / (1 - FE.white_part)
  return kb, { 1, 0.35 + 0.65 * t, 0.35 + 0.65 * t }
end

local ghost = nil -- 어니언 스킨: 앞 프레임을 반투명으로 그릴 때 투명도
local function draw_img(img, x, y, sx, w, h, tint, frozen, quad)
  if ghost then
    love.graphics.setColor(0.6, 0.8, 1, ghost)
    if quad then love.graphics.draw(img, quad, x, y, 0, sx, R.PIXEL, math.floor(w / 2), h - 1)
    else love.graphics.draw(img, x, y, 0, sx, R.PIXEL, math.floor(w / 2), h - 1) end
    return
  end
  local function d()
    if quad then love.graphics.draw(img, quad, x, y, 0, sx, R.PIXEL, math.floor(w / 2), h - 1)
    else love.graphics.draw(img, x, y, 0, sx, R.PIXEL, math.floor(w / 2), h - 1) end
  end
  if tint == "white" then
    love.graphics.setColor(1, 1, 1)
    d()
    love.graphics.setBlendMode("add") -- 하얀 실루엣: 원래 그림 위에 흰색을 두 번 더한다
    d(); d()
    love.graphics.setBlendMode("alpha")
    return
  end
  love.graphics.setColor(tint or { 1, 1, 1 })
  d()
  if frozen then
    -- 얼음 빛을 더해서(더하기 혼합) 얼어붙은 것이 한눈에 보이게
    love.graphics.setBlendMode("add")
    love.graphics.setColor(0.1, 0.35, 0.6)
    d()
    love.graphics.setBlendMode("alpha")
  end
end

-- 필드 위 개체(필드 좌표). 걸을 때 통통 튀고, 공격·맞기는 위 곡선대로.
-- 픽셀 점 하나(1x1 사각형 — 원·선 대신)
local function dot(x, y) love.graphics.rectangle("fill", math.floor(x + 0.5), math.floor(y + 0.5), 1, 1) end

-- 납작한 타원 둘레 점들(바닥에 깔린 고리): r 반지름, n 점 수, phase 회전
local function ring(cx, cy, r, n, phase, squash)
  for i = 0, n - 1 do
    local a = phase + i / n * math.pi * 2
    dot(cx + math.cos(a) * r, cy + math.sin(a) * r * (squash or 0.45))
  end
end

local function actor(def, e, color, frozen)
  local img, quad, fw, fh = R.frame_of(def, e)
  local casting = (e.skill_t or 0) > 0
  local ax, crouch = R.attack_pose(e)
  -- 프레임 그림이 있으면 동작은 그림이 보여 준다: 코드 젖힘·찌르기를 겹치면 그림이 앞뒤로 튄다
  if casting or quad then ax, crouch = 0, 0 end
  local kb, tint = R.hit_pose(e)
  if casting then kb = 0 end -- 스킬 쓰는 중엔 맞아도 제자리(번쩍임만)
  local x = math.floor(e.x + ax * e.face + kb + 0.5)
  local y = math.floor(e.y + 0.5)
  local w, h = fw, fh

  if not ghost then
    love.graphics.setColor(0, 0, 0, 0.35)
    love.graphics.ellipse("fill", x, y, math.max(5, w * 0.3), 3)
    if (e.guard_t or 0) > 0 then -- 보호막: 발밑에 도는 금빛 고리(끝나기 직전엔 깜빡임)
      if e.guard_t > 0.6 or math.floor(e.guard_t * 10) % 2 == 0 then
        UI.set(C.gold, 0.9)
        ring(x, y, math.max(8, w * 0.4), 12, (e.anim or 0) * 3)
        UI.set(C.orange, 0.7)
        ring(x, y, math.max(8, w * 0.4) + 2, 8, -(e.anim or 0) * 2)
      end
    end
  end

  local bob
  if def.fly then
    bob = -8 + math.floor(math.sin(e.anim * 6) * 2 + 0.5)
  elseif quad then -- 프레임 시트가 있으면 통통 튀기·숨쉬기는 프레임이 대신
    bob = 0
  elseif e.moving then
    bob = -math.floor(math.abs(math.sin(e.anim * 12)) * 2 + 0.5)
  else
    bob = (math.floor(e.anim * 2) % 2 == 0) and 0 or -1
  end
  bob = bob + crouch
  local flip = (def.faces or 1) ~= e.face
  if img then
    draw_img(img, x, y + bob, flip and -R.PIXEL or R.PIXEL, w, h, tint, frozen, quad)
  else
    love.graphics.setColor(tint == "white" and { 1, 1, 1 } or def.color)
    love.graphics.rectangle("fill", x - 7, y - 15 + bob, 14, 14)
    UI.text(def.glyph, x - 7, y - 11 + bob, C.ink, { width = 14, align = "center", shadow = false })
  end
  if ghost then return end
  if not e.boss then
    bar(x - 9, y - h + bob - 4, 18, e.hp / e.maxhp, color)
  end
  if (e.stun_t or 0) > 0 then -- 기절: 머리 위에서 도는 노란 별 3개
    local hy = y - h + bob - 8
    for i = 0, 2 do
      local a = (e.anim or 0) * 7 + i * math.pi * 2 / 3
      local sx, sy = x + math.cos(a) * 6, hy + math.sin(a) * 2
      UI.set(math.sin(a) > 0 and C.gold or C.orange)
      dot(sx, sy); dot(sx - 1, sy); dot(sx + 1, sy); dot(sx, sy - 1); dot(sx, sy + 1)
    end
  end
  if e.elite then
    love.graphics.setColor(1, 0.85, 0.3)
    local ty = y - h + bob - 7
    love.graphics.polygon("fill", x, ty - 3, x + 3, ty, x, ty + 3, x - 3, ty)
  end
end
R.actor = actor

-- 파편: 맞은 방향으로 퍼지며 감속하고 살짝 떨어진다. 처음 몇 프레임은 충격 십자.
local function sparks(f, cone, height)
  local p = 1 - f.t / f.dur
  local cx, cy = f.x, f.y - height
  if p < 0.22 then
    local r = p < 0.1 and 3 or 2
    UI.set(C.white)
    UI.rect(math.floor(cx - r), math.floor(cy), r * 2 + 1, 1)
    UI.rect(math.floor(cx), math.floor(cy - r), 1, r * 2 + 1)
    if p < 0.1 then UI.set(C.gold); UI.rect(math.floor(cx - 1), math.floor(cy - 1), 3, 3); UI.set(C.white); UI.rect(math.floor(cx), math.floor(cy), 1, 1) end
  end
  local base = (f.dir or 1) > 0 and 0 or math.pi
  for i = 1, f.n do
    local r1, r2 = rnd(f.seed or 0, i), rnd((f.seed or 0) + 7, i)
    local a = base + (r1 - 0.5) * cone
    local d = (10 + 22 * r2) * (f.big and 1.4 or 1) * ease_out(p, 3)
    local px = cx + math.cos(a) * d
    local py = cy + math.sin(a) * d * 0.7 + 18 * p * p
    UI.set(p < 0.35 and (i % 2 == 0 and C.white or C.gold) or (i % 2 == 0 and C.orange or C.ember), 1 - p * 0.6)
    local sz = (r2 > 0.55 and p < 0.5) and 2 or 1
    UI.rect(math.floor(px), math.floor(py), sz, sz)
  end
end
R.sparks = sparks

local function draw_effects(run)
  local D = run.data
  for _, f in ipairs(run.fx) do
    if f.kind == "impact" then
      sparks(f, 2.2, 11)
    elseif f.kind == "death" then
      local def = f.team == "enemy" and D.enemies_by_id[f.id] or D.symbols_by_id[f.id]
      local img = def and sprite(def.sprite or def.id)
      local p = 1 - f.t / f.dur
      if img then
        local w, h = img:getWidth(), img:getHeight()
        local flip = (def.faces or 1) ~= (f.face or 1)
        local up = math.floor(3 * ease_out(math.min(1, p / 0.3), 2) - 6 * math.max(0, p - 0.3) + 0.5)
        local x, y = math.floor(f.x + 0.5), math.floor(f.y + 0.5) - up + (def.fly and -8 or 0)
        if p < 0.3 then
          draw_img(img, x, y, flip and -R.PIXEL or R.PIXEL, w, h, "white")
        elseif math.floor(p * 24) % 2 == 0 then -- 깜빡이며 사라짐
          love.graphics.setColor(1, 1, 1, 1 - p)
          love.graphics.draw(img, x, y, 0, flip and -R.PIXEL or R.PIXEL, R.PIXEL, math.floor(w / 2), h - 1)
        end
      end
      if p < 0.7 then sparks({ t = f.t, dur = f.dur, x = f.x, y = f.y, dir = 1, n = f.boss and 16 or 8, seed = math.floor(f.x * 7 + f.y), big = true }, math.pi * 2, 10) end
    elseif f.kind == "slam" then
      -- 내려찍기: 땅에서 퍼지는 먼지 고리 두 겹 + 튀는 돌 조각
      local p = 1 - f.t / f.dur
      local r = f.r * ease_out(p, 2.5)
      local a = p < 0.6 and 1 or (1 - (p - 0.6) / 0.4)
      UI.set(C.mist, a)
      ring(f.x, f.y, r, 28, 0)
      UI.set(C.oak, a)
      ring(f.x, f.y, r * 0.75, 20, 0.15)
      UI.set(C.wood, a)
      for i = 1, 8 do
        local ang = rnd(f.seed or 0, i) * math.pi * 2
        local dist = r * (0.5 + rnd(f.seed or 0, i + 20) * 0.5)
        local up = math.sin(math.min(1, p * 1.6) * math.pi) * (4 + rnd(f.seed or 0, i + 40) * 6)
        love.graphics.rectangle("fill", math.floor(f.x + math.cos(ang) * dist), math.floor(f.y + math.sin(ang) * dist * 0.45 - up), 2, 2)
      end
    elseif f.kind == "beam" then
      -- 광선: 굵게 번쩍 → 가늘어지며 사라짐(하늘색 몸통 + 흰 심지, 2칸 점)
      local p = 1 - f.t / f.dur
      local dx, dy = f.x2 - f.x1, f.y2 - f.y1
      local d = math.max(1, math.sqrt(dx * dx + dy * dy))
      local half = math.max(1, math.floor(f.w * (1 - p) * 0.6))
      for i = 0, d, 2 do
        local x, y = math.floor(f.x1 + dx / d * i), math.floor(f.y1 + dy / d * i - 8)
        UI.set(C.sky, 1 - p * 0.6)
        love.graphics.rectangle("fill", x, y - half, 2, half * 2)
        UI.set(C.white, 1 - p)
        love.graphics.rectangle("fill", x, y - 1, 2, 2)
      end
    elseif f.kind == "rain" then
      -- 화살비: 위에서 비스듬히 떨어지는 짧은 화살들 + 땅에 닿은 자리 먼지
      local p = 1 - f.t / f.dur
      for i = 1, 10 do
        local ang = rnd(f.seed or 0, i) * math.pi * 2
        local dist = f.r * math.sqrt(rnd(f.seed or 0, i + 30))
        local gx, gy = f.x + math.cos(ang) * dist, f.y + math.sin(ang) * dist * 0.5
        local q = math.min(1, p * 1.6 + rnd(f.seed or 0, i + 60) * 0.3)
        if q < 1 then
          local x, y = math.floor(gx - (1 - q) * 10), math.floor(gy - (1 - q) * 40)
          UI.set(C.white, 1)
          love.graphics.rectangle("fill", x, y, 1, 4)
        else
          UI.set(C.mist, 1 - p)
          love.graphics.rectangle("fill", math.floor(gx) - 1, math.floor(gy), 3, 1)
        end
      end
    elseif f.kind == "guard" then
      -- 보호: 시전자에게서 퍼지는 금빛 고리(보호막이 닿는 범위)
      local p = 1 - f.t / f.dur
      UI.set(C.gold, 1 - p)
      ring(f.x, f.y, f.r * ease_out(p, 2), 36, 0)
      UI.set(C.white, (1 - p) * 0.8)
      ring(f.x, f.y, f.r * ease_out(p, 2) - 2, 24, 0.1)
    elseif f.kind == "number" then
      local p = 1 - f.t / f.dur
      local rise = math.floor(16 * ease_out(p, 3))
      local col = f.hurt and C.ember or (f.big and C.gold or C.white)
      local sc = p < 0.12 and 2 or 1 -- 튀어나오듯 크게 → 원래 크기
      local txt = tostring(f.v)
      UI.text(txt, math.floor(f.x - 20), math.floor(f.y - 30 - rise), col,
        { width = 40, align = "center", scale = sc, alpha = p > 0.7 and (1 - (p - 0.7) / 0.3) or 1 })
    end
  end
end

local function floor(F)
  if L.floor == "stone" then
    -- 어두운 돌바닥: 줄마다 반 칸 어긋난 벽돌, 가끔 밝은 돌
    love.graphics.setColor(0.09, 0.09, 0.1)
    love.graphics.rectangle("fill", 0, 0, F.w, F.h)
    for ty = 0, F.h - 1, 12 do
      local off = (ty / 12) % 2 == 0 and 0 or 8
      for tx = -off, F.w - 1, 16 do
        local light = ((tx + off) / 16 * 7 + ty / 12 * 13) % 9 == 0
        love.graphics.setColor(light and { 0.17, 0.16, 0.18 } or { 0.13, 0.13, 0.15 })
        local x0 = math.max(0, tx + 1)
        local x1 = math.min(F.w, tx + 16)
        if x1 > x0 then love.graphics.rectangle("fill", x0, ty + 1, x1 - x0, math.min(11, F.h - ty - 1)) end
      end
    end
  else
    -- 어두운 풀밭 체크무늬
    love.graphics.setColor(0.16, 0.2, 0.16)
    love.graphics.rectangle("fill", 0, 0, F.w, F.h)
    love.graphics.setColor(0.18, 0.23, 0.17)
    for ty = 0, F.h - 1, 16 do
      for tx = 0, F.w - 1, 16 do
        if ((tx + ty) / 16) % 2 == 0 then love.graphics.rectangle("fill", tx, ty, math.min(16, F.w - tx), math.min(16, F.h - ty)) end
      end
    end
  end
end

-- 필드 내용(필드 좌표계에서 그림)
local function field_contents(run)
  local D, F = run.data, run.data.balance.field
  floor(F)

  -- y 순서로 그려서 앞뒤가 맞게
  local list = { { D.hero, run.hero, C.gold } }
  for _, u in ipairs(run.units) do list[#list + 1] = { D.symbols_by_id[u.id], u, C.lime } end
  for _, e in ipairs(run.enemies) do list[#list + 1] = { D.enemies_by_id[e.id], e, C.ember } end
  table.sort(list, function(a, b) return a[2].y < b[2].y end)
  local frozen = run.buffs and run.buffs.freeze
  for _, it in ipairs(list) do actor(it[1], it[2], it[3], frozen and it[3] == C.ember) end

  -- 수호 방패: 영웅 둘레 파란 픽셀 고리(깜빡임)
  if run.buffs and run.buffs.shield and (run.buffs.shield > 1 or math.floor(run.buffs.shield * 8) % 2 == 0) then
    UI.set(C.sky, 0.85)
    local hx, hy = math.floor(run.hero.x + 0.5), math.floor(run.hero.y + 0.5) - 12
    for a = 0, 23 do
      local an = a / 24 * math.pi * 2
      UI.rect(math.floor(hx + math.cos(an) * 16), math.floor(hy + math.sin(an) * 18), 1, 1)
    end
  end

  -- 화살
  love.graphics.setColor(0.95, 0.9, 0.7)
  for _, f in ipairs(run.fx) do
    if f.kind == "arrow" then
      local p = 1 - f.t / f.dur
      local x = f.x1 + (f.x2 - f.x1) * p
      local y = f.y1 + (f.y2 - f.y1) * p - 10
      local dx, dy = f.x2 - f.x1, f.y2 - f.y1
      local d = math.max(1, math.sqrt(dx * dx + dy * dy))
      love.graphics.line(x, y, x - dx / d * 6, y - dy / d * 6)
    end
  end
  -- 폭탄: 퍼지는 불꽃 고리(2x2 픽셀 점)
  for _, f in ipairs(run.fx) do
    if f.kind == "blast" then
      local p = 1 - f.t / f.dur
      local r = f.r * (0.35 + 0.65 * p)
      local n = math.floor(r * 0.8)
      for a = 0, n - 1 do
        local an = a / n * math.pi * 2
        UI.set(a % 3 == 0 and C.gold or C.orange, 1 - p * 0.7)
        UI.rect(math.floor(f.x + math.cos(an) * r), math.floor(f.y + math.sin(an) * r * 0.7), 2, 2)
      end
      UI.set(C.ember, 0.35 * (1 - p))
      UI.rect(math.floor(f.x - 3), math.floor(f.y - 3), 6, 6)
    end
  end

  draw_effects(run)

  -- 영웅 머리 위 표시
  local h = run.hero
  local himg = sprite(D.hero.sprite or D.hero.id)
  love.graphics.setColor(0.95, 0.9, 0.4)
  local hx, hy = math.floor(h.x + 0.5), math.floor(h.y + 0.5) - (himg and himg:getHeight() or 16) - 10
  love.graphics.polygon("fill", hx - 3, hy, hx + 3, hy, hx, hy + 4)
end

-- 카메라: 영웅을 화면 가운데에 두되 필드 밖은 안 보이게(camera 배치만)
local function camera(run)
  if not L.camera then return 0, 0 end
  local F, V, s = run.data.balance.field, L.view, L.scale
  local fw, fh = F.w * s, F.h * s
  local cx = fw > V.w and math.max(0, math.min(fw - V.w, run.hero.x * s - V.w / 2)) or (fw - V.w) / 2
  local cy = fh > V.h and math.max(0, math.min(fh - V.h, run.hero.y * s - V.h / 2)) or (fh - V.h) / 2
  return math.floor(cx), math.floor(cy)
end

-- 화면 좌표 → 필드 좌표(필드 밖이면 nil). 테스트 맵에서 클릭한 자리에 소환할 때 쓴다.
function R.to_field(run, gx, gy)
  local V, s = L.view, L.scale
  if gx < V.x or gx >= V.x + V.w or gy < V.y or gy >= V.y + V.h then return nil end
  local cx, cy = camera(run)
  return (gx - V.x + cx) / s, (gy - V.y + cy) / s
end

-- 모션 보기 공격 칸의 상대: 아군이면 첫 번째 적, 적이면 영웅
function R.dummy_for(run, sel)
  local c = run.sandbox.list[sel]
  if c.team == "ally" then return run.data.enemies[1] end
  return run.data.hero
end

-- ===== 모션 보기(테스트 맵 M 키): 고른 캐릭터의 동작을 칸마다 크게(정수배) =====
local Motion = require("src.core.motion")
local function draw_motion(run)
  local sb = run.sandbox
  local m = sb.motion
  if not m then return end
  local def, c = m.def, sb.list[sb.sel]
  local V = L.view
  local ax = L.slot.overlay and (L.slot.x + L.slot.cell * 3 + 10) or V.x
  local ay, aw, ah = V.y, V.x + V.w - ax, V.h
  if L.slot.overlay then
    UI.set(C.ink); UI.rect(V.x, V.y, V.w, V.h)
  else
    UI.panel(V.x - 5, V.y - 5, V.w + 10, V.h + 10, L.floor == "stone" and "stone" or "wood")
    UI.set(C.ink); UI.rect(V.x, V.y, V.w, V.h)
  end
  local img = sprite(def.sprite or def.id)
  local w, h = img and img:getWidth() or 16, img and img:getHeight() or 16
  local cw, ch = math.floor((aw - 8) / 3), math.floor((ah - 22) / 2)
  local z = math.max(1, math.min(4, math.floor((ch - 24) / (h + 4)), math.floor((cw - 10) / (w + 6))))
  local an = Anims[def.sprite or def.id]
  local nf, has_extra = 0, false
  for k in pairs(an or {}) do
    nf = nf + 1
    if k ~= "idle" and k ~= "walk" and k ~= "attack" and k ~= "hit" then has_extra = true end
  end
  local head = string.format("%s  %dX%d PX  ZOOM X%d  SPEED %s%s  %s%s", def.name, w, h, z,
    sb.slow and "1/4" or "1", sb.paused and "  PAUSED" or "", nf > 0 and ("FRAMES " .. nf .. " ACTIONS") or "NO FRAMES (CODE MOTION)",
    sb.onion and "  ONION" or "")
  UI.text(head, ax + 6, ay + 5, C.gold)
  local color = c.team == "ally" and C.lime or C.ember
  local cells = {}
  for i, k in ipairs(Motion.ORDER) do cells[i] = { k, Motion.LABEL[k], z } end
  cells[6] = { "walk", "GAME SIZE X1", 1 }
  for i, cell in ipairs(cells) do
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    local x, y = ax + 4 + col * cw, ay + 18 + row * ch
    UI.inset(x, y, cw - 4, ch - 4, i == 6 and C.night or C.ink, C.night)
    local extra = cell[1] == "attack" and sb.motion_act and an and an[sb.motion_act] and sb.motion_act ~= "attack"
    UI.text(extra and (string.upper(sb.motion_act) .. "  (N NEXT)") or (cell[1] == "attack" and has_extra and "ATTACK  (N SKILLS)") or cell[2],
      x + 4, y + 4, extra and C.gold or (i == 6 and C.lilac or C.mist))
    local e = Motion.get(m, cell[1])
    local gx, gy = math.floor(x + (cw - 4) / 2), y + ch - 14
    UI.set(C.night); UI.rect(x + 6, gy + 1, cw - 16, 1) -- 바닥 선
    love.graphics.setScissor(x + 1, y + 1, cw - 6, ch - 6)
    love.graphics.push()
    love.graphics.translate(gx, gy)
    if extra then
      -- 스킬 동작: 혼자 처음부터 끝까지 반복
      love.graphics.scale(cell[3], cell[3])
      local se = setmetatable({ x = 0, force_act = sb.motion_act, anim = (m.t or 0), atk_t = 0, hit_t = 0, moving = false }, { __index = e })
      actor(def, se, color)
    elseif cell[1] == "attack" and m.dummy then
      -- 공격 칸: 왼쪽에 나, 오른쪽에 맞는 상대. 그림이 겹치지 않게 그림 폭만큼 띄우고, 둘 다 들어가게 배율을 낮춘다
      local dimg = sprite(m.dummy_def.sprite or m.dummy_def.id)
      local dw = dimg and dimg:getWidth() or 16
      local aw_ = (an and an.attack and an.attack.w) or w -- 공격 프레임이 더 넓으면 그만큼 띄움
      local gap = math.max(def.ranged and 44 or (def.range or 16), math.floor((math.max(w, aw_) + dw) / 2) - 8)
      local span = math.floor(math.max(w, aw_) / 2) + gap + math.floor(dw / 2) + 2
      local za = math.max(1, math.min(cell[3], math.floor((cw - 6) / span)))
      love.graphics.scale(za, za)
      local lx = -math.floor(span / 2) + math.floor(w / 2) + 2
      e.x = lx
      m.dummy.x = lx + gap
      actor(def, e, color)
      actor(m.dummy_def, m.dummy, c.team == "ally" and C.ember or C.lime)
      for _, f in ipairs(m.fx) do
        f.x, f.y = lx + gap - 4, 0
        sparks(f, 2.2, 11)
      end
      if def.ranged and e.atk_t > 0 then -- 원거리: 화살이 상대에게
        local p = math.min(1, (1 - e.atk_t / FE.attack_time) / 0.4)
        love.graphics.setColor(0.95, 0.9, 0.7)
        local ax = lx + 6 + (gap - 10) * ease_in(p, 1.5)
        love.graphics.line(ax, -10, ax - 6, -10)
      end
    else
      love.graphics.scale(cell[3], cell[3])
      e.x = 0
      local an = Anims[def.sprite or def.id]
      local a = an and an[cell[1] == "idle" and "idle" or "walk"]
      if sb.onion and a and (cell[1] == "walk" or cell[1] == "idle") then
        -- 어니언 스킨: 바로 앞 프레임을 하늘색 반투명으로 → 프레임 사이 움직임·떨림이 보임
        local prev = setmetatable({ anim = e.anim - 1 / (a.fps or 8) }, { __index = e })
        ghost = 0.4
        actor(def, prev, color)
        ghost = nil
      end
      actor(def, e, color)
    end
    love.graphics.pop()
    love.graphics.setScissor()
  end
end

local function draw_field(run)
  local D, F = run.data, run.data.balance.field
  local V, s = L.view, L.scale
  -- 카메라: 영웅을 화면 가운데에 두되 필드 밖은 안 보이게
  if not L.slot.overlay then
    UI.panel(V.x - 5, V.y - 5, V.w + 10, V.h + 10, L.floor == "stone" and "stone" or "wood")
  end
  local cx, cy = camera(run)
  if L.camera then
    love.graphics.setColor(0.05, 0.05, 0.07)
    love.graphics.rectangle("fill", V.x, V.y, V.w, V.h)
    love.graphics.setScissor(V.x, V.y, V.w, V.h)
  end
  local shx, shy = 0, 0
  if run.shake and run.shake > 0.2 then -- 화면 흔들림(정수 픽셀)
    local tt = love.timer.getTime()
    shx = math.floor(math.sin(tt * 71) * run.shake + 0.5)
    shy = math.floor(math.cos(tt * 89) * run.shake * 0.6 + 0.5)
  end
  love.graphics.push()
  love.graphics.translate(V.x - cx + shx * s, V.y - cy + shy * s)
  love.graphics.scale(s, s)
  field_contents(run)
  love.graphics.pop()
  love.graphics.setScissor()

  if L.vignette then
    -- 가장자리를 어둡게(횃불 아래 던전 느낌)
    for i = 1, 6 do
      love.graphics.setColor(0, 0, 0, 0.09)
      love.graphics.rectangle("fill", V.x, V.y, V.w, i * 4)
      love.graphics.rectangle("fill", V.x, V.y + V.h - i * 4, V.w, i * 4)
      love.graphics.rectangle("fill", V.x, V.y, i * 5, V.h)
      love.graphics.rectangle("fill", V.x + V.w - i * 5, V.y, i * 5, V.h)
    end
  end

  -- 보스 체력바(필드 아래쪽, 화면 좌표)
  for _, e in ipairs(run.enemies) do
    local def = D.enemies_by_id[e.id]
    if e.boss then
      local bx, by, bw = V.x + 10, V.y + V.h - 26, V.w - 20
      UI.panel(bx, by, bw, 20, "red", 0.95)
      UI.icon("skull", bx + 7, by + 7)
      UI.text(def.name, bx + 18, by + 7, C.white)
      local tx = bx + 26 + UI.width(def.name)
      UI.bar(tx, by + 7, bw - (tx - bx) - 9, 5, e.hp / e.maxhp, C.red, C.ember)
      break
    end
  end
end

local function draw_slot(run)
  local D = run.data
  local gx, gy, cell = L.slot.x, L.slot.y, L.slot.cell
  UI.panel(gx - 7, gy - 7, cell * 3 + 11, cell * 3 + 42, L.floor == "stone" and "stone" or "wood", L.slot.overlay and 0.92 or 1)
  local hit = {}
  for _, line in ipairs(run.last_lines) do
    for _, rc in ipairs(Slot.LINES[line.index]) do hit[rc[1] * 10 + rc[2]] = true end
  end
  for r = 1, 3 do
    for c = 1, 3 do
      local x, y = gx + (c - 1) * cell, gy + (r - 1) * cell
      local on = hit[r * 10 + c]
      UI.inset(x, y, cell - 3, cell - 3, on and C.wood or C.ink, on and C.gold or C.night)
      if on then
        UI.set(C.gold)
        UI.rect(x, y, cell - 3, 1); UI.rect(x, y, 1, cell - 3)
        UI.rect(x + cell - 4, y, 1, cell - 3); UI.rect(x, y + cell - 4, cell - 3, 1)
      end
      if run.grid then icon(D.symbols_by_id[run.grid[r][c]], x, y - 3, cell - 3) end
    end
  end
  local ty = gy + cell * 3 + 4
  UI.icon("unit", gx, ty)
  UI.text(string.format("%d/%d", #run.units, run:max_units()), gx + 10, ty, C.mist)
  if run.phase == "fight" then
    UI.icon("skull", gx + 54, ty)
    UI.text(tostring(#run.spawn_queue + #run.enemies), gx + 64, ty, C.ember)
  end
  if run.phase == "prep" then
    UI.icon("coin", gx, ty + 13)
    UI.text("SPIN " .. run:spin_cost(), gx + 10, ty + 13, run:can_spin() and C.gold or C.gray)
  end
  R.draw_bag(run)
end

-- ===== 테스트 맵: 캐릭터 고르기 판 + 고른 캐릭터 정보 =====
local function palette_layout(run)
  local gx, gy, cell = L.slot.x, L.slot.y, L.slot.cell
  local n = #run.sandbox.list
  local cs = n <= 9 and cell or 32
  local t = {}
  for i = 1, n do
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    t[i] = { x = gx + col * cs, y = gy + 10 + row * cs, w = cs - 3, h = cs - 3 }
  end
  return t, cs, math.ceil(n / 3)
end

function R.palette_rects(run)
  return (palette_layout(run))
end

local function sandbox_icon(def, r)
  local img = sprite(def.sprite or def.id)
  if not img then icon(def, r.x, r.y, r.w); return end
  love.graphics.setColor(1, 1, 1)
  if img:getHeight() <= r.h and img:getWidth() <= r.w then
    love.graphics.draw(img, math.floor(r.x + r.w / 2 - img:getWidth() / 2), math.floor(r.y + r.h - img:getHeight()))
  else -- 칸보다 큰 그림(보스)은 줄이지 않고 윗부분만 보여 준다(픽셀 크기 통일)
    love.graphics.setScissor(r.x + 1, r.y + 1, r.w - 2, r.h - 2)
    love.graphics.draw(img, math.floor(r.x + r.w / 2 - img:getWidth() / 2), r.y + 2)
    love.graphics.setScissor()
  end
end

local function draw_sandbox(run)
  local D, sb = run.data, run.sandbox
  local gx, gy = L.slot.x, L.slot.y
  local cells, cs, rows = palette_layout(run)
  local style = L.floor == "stone" and "stone" or "wood"
  local alpha = L.slot.overlay and 0.92 or 1
  local pw = cs * 3 + 11
  UI.panel(gx - 7, gy - 7, pw, rows * cs + 22, style, alpha)
  UI.text("PICK", gx, gy - 1, C.mist)
  for i, r in ipairs(cells) do
    local c = sb.list[i]
    local on = i == sb.sel
    UI.inset(r.x, r.y, r.w, r.h, on and C.wood or C.ink, on and C.gold or C.night)
    sandbox_icon(c.def, r)
    UI.set(c.team == "ally" and C.lime or C.ember)
    UI.rect(r.x + r.w - 5, r.y + 2, 3, 3)
    if on then
      UI.set(C.gold)
      UI.rect(r.x, r.y, r.w, 1); UI.rect(r.x, r.y, 1, r.h)
      UI.rect(r.x + r.w - 1, r.y, 1, r.h); UI.rect(r.x, r.y + r.h - 1, r.w, 1)
    end
    if i <= 9 then UI.text(tostring(i), r.x + 2, r.y + 2, on and C.gold or C.gray) end
  end

  -- 고른 캐릭터 정보
  local c = sb.list[sb.sel]
  local d = c.def
  local y = gy - 7 + rows * cs + 26
  UI.panel(gx - 7, y, pw, 128, "dark", alpha)
  UI.text(d.name, gx + 1, y + 8, C.white)
  UI.text(c.team == "ally" and "ALLY" or "ENEMY", gx + pw - 16 - UI.width(c.team == "ally" and "ALLY" or "ENEMY"), y + 8,
    c.team == "ally" and C.lime or C.ember)
  local stats = {
    { "HP", d.hp }, { "ATK", d.atk }, { "SPD", d.speed }, { "RNG", d.range }, { "CD", d.cooldown },
    { "KILLS", sb.kills[d.id] or 0 }, { "DMG", math.floor(sb.dmg[d.id] or 0) },
  }
  for i, st in ipairs(stats) do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    local sx, sy = gx + 1 + col * 64, y + 24 + row * 12
    UI.text(st[1], sx, sy, C.gray)
    UI.text(tostring(st[2]), sx + 30, sy, i >= 6 and C.gold or C.white)
  end
  UI.text("CLICK FIELD = SPAWN", gx + 1, y + 78, C.lilac)
  UI.text("SHIFT+CLICK = 5", gx + 1, y + 90, C.lilac)
  UI.text("HERO DEATHS " .. sb.hero_deaths, gx + 1, y + 106, C.mist)
end

-- 가방(아이템 칸) + 지속 효과 남은 시간. 칸은 10라운드마다 늘어나서 한 줄에 4칸씩 줄바꿈
local BUFF_ICON = { freeze = "frost", rally = "horn", shield = "aegis" }
local function bag_layout(run)
  local gx, gy, cell = L.slot.x, L.slot.y, L.slot.cell
  local x, y, w = gx - 7, gy + cell * 3 + 40, cell * 3 + 11
  local n = run:bag_size()
  local per = n <= 3 and 3 or 4
  local rows = math.ceil(n / per)
  local cs = math.floor((w - 16 - (per - 1) * 4) / per)
  local ch = n <= 3 and 38 or 30
  local t = {}
  for i = 1, n do
    local col, row = (i - 1) % per, math.floor((i - 1) / per)
    t[i] = { x = x + 8 + col * (cs + 4), y = y + 18 + row * (ch + 4), w = cs, h = ch }
  end
  return t, x, y, w, 18 + rows * (ch + 4) + 6
end

function R.draw_bag(run)
  local D = run.data
  local cells, x, y, w, h = bag_layout(run)
  UI.panel(x, y, w, h, L.floor == "stone" and "stone" or "wood", L.slot.overlay and 0.92 or 1)
  UI.text("ITEMS " .. #run.bag .. "/" .. #cells, x + 8, y + 7, C.mist)
  local Items = require("src.core.items")
  for i, r in ipairs(cells) do
    local id = run.bag[i]
    local it = id and D.items_by_id[id]
    local usable = it and Items.can_use(run, it)
    UI.inset(r.x, r.y, r.w, r.h, usable and C.night or C.ink, usable and C.lilac or C.night)
    if it then
      UI.icon(it.icon, r.x + math.floor(r.w / 2) - 10, r.y + math.floor(r.h / 2) - 10, 3)
      if not usable then UI.set(C.ink, 0.55); UI.rect(r.x + 1, r.y + 1, r.w - 2, r.h - 2) end
    end
    UI.set(C.ink); UI.rect(r.x, r.y, 9, 9)
    UI.set(usable and C.gold or C.gray); UI.rect(r.x + 1, r.y + 1, 7, 7)
    UI.text(tostring(i % 10), r.x + 2, r.y + 1, C.ink, { shadow = false })
  end
  local bx = x + 64
  for _, k in ipairs({ "freeze", "rally", "shield" }) do
    local t = run.buffs and run.buffs[k]
    if t then
      UI.icon(BUFF_ICON[k], bx, y + 6)
      UI.text(string.format("%d", math.ceil(t)), bx + 9, y + 7, C.gold)
      bx = bx + 20
    end
  end
end

-- 가방 칸 위치(클릭용)
function R.bag_rects(run)
  return (bag_layout(run))
end

local function medal(m, x, y)
  local c = m.color
  local rows = { "..KKK..", ".KhccK.", "KhcccdK", "KcccccK", "KcccddK", ".KcddK.", "..KKK.." }
  for iy = 1, 7 do
    for ix = 1, 7 do
      local k = rows[iy]:sub(ix, ix)
      if k ~= "." then
        if k == "K" then UI.set(C.ink)
        elseif k == "h" then love.graphics.setColor(1, 1, 1)
        elseif k == "d" then love.graphics.setColor(c[1] * 0.6, c[2] * 0.6, c[3] * 0.6)
        else love.graphics.setColor(c) end
        UI.rect(x + ix - 1, y + iy - 1, 1, 1)
      end
    end
  end
end

-- 메달 개수 줄
function R.medal_row(medals, x, y, D)
  for _, m in ipairs(D.endless.medals) do
    local n = medals[m.id] or 0
    medal(m, x, y)
    UI.text(tostring(n), x + 10, y, n > 0 and C.white or C.gray)
    x = x + 14 + UI.width(tostring(n)) + 6
  end
end

function R.draw(run)
  local D = run.data
  love.graphics.clear(C.ink[1], C.ink[2], C.ink[3])

  local side = run.sandbox and draw_sandbox or draw_slot
  local main = (run.sandbox and run.sandbox.motion_on) and draw_motion or draw_field
  if L.slot.overlay then
    main(run)
    side(run)
  else
    side(run)
    main(run)
  end
  if run.sandbox then return R.draw_sandbox_hud(run) end

  -- 상단 정보 줄
  local boss = run.endless and run:is_boss_round()
  UI.panel(2, 1, 636, 22, boss and "red" or "dark", 0.96)
  local x = 10
  UI.icon("heart", x, 8); x = x + 10
  local hp = string.format("%d/%d", math.max(0, math.ceil(run.hero.hp)), run.hero.maxhp)
  UI.text(hp, x, 8, run.hero.hp < run.hero.maxhp * 0.3 and C.ember or C.white); x = x + UI.width(hp) + 14
  UI.icon("coin", x, 8); x = x + 10
  UI.text(tostring(run.gold), x, 8, C.gold); x = x + UI.width(tostring(run.gold)) + 14
  if run.endless then
    UI.icon("sword", x, 8); x = x + 10
    UI.text("ROUND " .. run.round, x, 8, boss and C.gold or C.white); x = x + UI.width("ROUND " .. run.round) + 12
    if boss then UI.text("BOSS ROUND", x, 8, C.ember); x = x + UI.width("BOSS ROUND") + 12 end
    if R.best then
      UI.icon("crown", x, 8); x = x + 10
      UI.text("BEST " .. R.best, x, 8, C.mist)
    end
  else
    UI.icon("sword", x, 8); x = x + 10
    UI.text(string.format("WAVE %d/%d", run.wave, #D.stages), x, 8, C.white)
  end
  local tag = ({ prep = "READY", fight = "FIGHT", draft = "UPGRADE", won = "VICTORY", lost = "DEFEAT" })[run.phase] or run.phase
  if run.endless then
    R.medal_row(run.medals, 470, 8, D)
  else
    UI.text(tag, 630 - UI.width(tag), 8, run.phase == "fight" and C.ember or C.gold)
  end

  -- 하단 조작 안내(키 모양)
  local keys = { { "SPACE", "SPIN" }, { "ENTER", "FIGHT" }, { "1-0", "ITEM" }, { "R", "RESTART" }, { "ESC", "TITLE" } }
  if run.phase == "fight" then keys = { { "WASD", "MOVE HERO" }, { "1-0", "USE ITEM" } } end
  if run.phase == "draft" then keys = { { "1" }, { "2" }, { "3", "PICK AN UPGRADE  (OR CLICK A CARD)" } } end
  if run.phase == "won" or run.phase == "lost" then keys = { { "R", "TRY AGAIN" }, { "ESC", "TITLE" } } end
  if run.phase == "draft" then R.draw_draft(run) end
  if run.endless and run.phase == "lost" then R.draw_gameover(run) end

  UI.keys(keys, 10, 340)
  if run.phase == "fight" then UI.text("HERO AND UNITS ATTACK AUTOMATICALLY", 200, 343, C.lilac) end
  R.draw_item_tip(run)
  R.draw_toasts()
end

function R.draw_sandbox_hud(run)
  local sb = run.sandbox
  UI.panel(2, 1, 636, 22, "dark", 0.96)
  local x = 10
  UI.icon("crown", x, 8); x = x + 10
  UI.text("TEST MAP", x, 8, C.gold); x = x + UI.width("TEST MAP") + 16
  UI.icon("unit", x, 8); x = x + 10
  UI.text("ALLIES " .. #run.units, x, 8, C.lime); x = x + UI.width("ALLIES " .. #run.units) + 14
  UI.icon("skull", x, 8); x = x + 10
  UI.text("ENEMIES " .. #run.enemies, x, 8, C.ember); x = x + UI.width("ENEMIES " .. #run.enemies) + 14
  UI.icon("heart", x, 8); x = x + 10
  UI.text(sb.god and "HERO GOD ON" or "HERO GOD OFF", x, 8, sb.god and C.sky or C.gray)
  x = x + UI.width(sb.god and "HERO GOD ON" or "HERO GOD OFF") + 14
  if sb.waves then -- 적 웨이브: 라운드(다음 라운드 대기 중이면 초)
    local wt = "WAVE " .. sb.round
    if #run.enemies == 0 and #run.spawn_queue == 0 then wt = wt .. " NEXT " .. math.max(1, math.ceil(sb.next_t)) end
    UI.text(wt, x, 8, C.orange)
  else
    UI.text("WAVES OFF", x, 8, C.gray)
  end
  if sb.paused then UI.text("PAUSED", 630 - UI.width("PAUSED"), 8, C.ember)
  elseif sb.motion_on then UI.text("MOTION VIEW", 630 - UI.width("MOTION VIEW"), 8, C.gold) end
  if sb.motion_on then
    UI.keys({ { "Q/E", "PICK" }, { "M", "BACK" }, { "N", "SKILL" }, { "T", "SLOW" }, { "O", "ONION" }, { "P", "PAUSE" }, { "F", "STEP" },
      { "ESC", "TITLE" } }, 10, 340)
  else
    UI.keys({ { "Q/E", "PICK" }, { "M", "MOTION" }, { "V", "WAVES" }, { "C", "CLEAR FOES" }, { "X", "CLEAR ALLIES" }, { "G", "GOD" },
      { "P", "PAUSE" }, { "ESC", "TITLE" } }, 10, 340)
  end
  R.draw_toasts()
end

-- 가방 아이템 설명: 마우스를 올린 칸(없으면 준비 단계에서 첫 칸)
function R.draw_item_tip(run)
  if run.phase ~= "prep" and run.phase ~= "fight" then return end
  local mx, my = 0, 0
  if love.mouse then mx, my = love.mouse.getPosition() end
  mx, my = R.to_game(mx, my)
  for i, r in ipairs(R.bag_rects(run)) do
    local id = run.bag[i]
    if id and mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h then
      local it = run.data.items_by_id[id]
      local w = math.max(UI.width(it.name), UI.width(it.desc)) + 16
      local tx, ty = r.x, r.y - 34
      UI.panel(tx, ty, w, 32, "dark")
      UI.text(it.name, tx + 8, ty + 7, C.gold)
      UI.text(it.desc, tx + 8, ty + 18, C.mist)
    end
  end
end

-- 창 좌표 → 게임 좌표(창 크기 = 게임 크기 640x360 이라 그대로)
function R.to_game(x, y) return x, y end

-- 강화 카드 위치(클릭 판정에도 씀)
function R.card_rects(n)
  local w, h, gap = 150, 156, 14
  local x0 = math.floor((640 - (w * n + gap * (n - 1))) / 2)
  local t = {}
  for i = 1, n do t[i] = { x = x0 + (i - 1) * (w + gap), y = 100, w = w, h = h } end
  return t
end

local function dim()
  UI.set(C.ink, 0.78)
  UI.rect(0, 0, 640, 360)
end

function R.draw_draft(run)
  local D = run.data
  dim()
  UI.ribbon("ROUND " .. run.cleared .. " CLEAR!", 320, 52, "gold")
  UI.text("CHOOSE ONE UPGRADE", 0, 76, C.mist, { width = 640, align = "center" })
  local mx, my = 0, 0
  if love.mouse then mx, my = love.mouse.getPosition() end
  local gx, gy = R.to_game(mx, my)
  for i, r in ipairs(R.card_rects(#run.offer)) do
    local up = D.upgrades_by_id[run.offer[i]]
    local hover = gx >= r.x and gx <= r.x + r.w and gy >= r.y and gy <= r.y + r.h
    UI.panel(r.x, r.y, r.w, r.h, hover and "gold" or "wood")
    -- 그림 받침
    UI.inset(r.x + 10, r.y + 12, r.w - 20, 70, C.ink, C.night)
    local defs = {}
    local def = up.target and D.symbols_by_id[up.target]
    if up.kind == "hero_hp" or up.kind == "hero_atk" then def = D.hero end
    if def then defs = { def }
    elseif up.target == "all" then
      for _, sdef in ipairs(D.symbols) do if not sdef.gold then defs[#defs + 1] = sdef end end
    end
    for j, d in ipairs(defs) do
      local img = sprite(d.sprite or d.id)
      if img then
        local cx = math.floor(r.x + r.w / 2 + (j - (#defs + 1) / 2) * 40)
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(img, cx, r.y + 47, 0, 2, 2, math.floor(img:getWidth() / 2), math.floor(img:getHeight() / 2))
      end
    end
    if #defs == 0 then
      local ic = ({ max_units = "unit", spin_cost = "coin", gold = "coin" })[up.kind] or "sword"
      UI.icon(ic, r.x + r.w / 2 - 14, r.y + 33, 4)
    end
    -- 번호 단추
    UI.set(C.ink); UI.rect(r.x + 6, r.y + 6, 13, 13)
    UI.set(hover and C.gold or C.oak); UI.rect(r.x + 7, r.y + 7, 11, 11)
    UI.text(tostring(i), r.x + 10, r.y + 9, C.ink, { shadow = false })
    local big = UI.width(up.name, 2) <= r.w - 16
    UI.text(up.name, r.x + 6, r.y + (big and 89 or 92), hover and C.gold or C.white, { width = r.w - 12, align = "center", scale = big and 2 or 1 })
    UI.text(up.desc, r.x + 10, r.y + 108, C.mist, { width = r.w - 20, align = "center" })
    local have = run.picks[up.id] or 0
    if have > 0 then
      UI.text("OWNED X" .. have, r.x, r.y + r.h - 18, C.lime, { width = r.w, align = "center" })
    end
  end
end

function R.draw_gameover(run)
  local D = run.data
  dim()
  UI.panel(150, 80, 340, 196, "red")
  UI.ribbon("DEFEATED", 320, 74, "red")
  UI.text("FELL ON ROUND " .. run.round, 150, 104, C.ember, { width = 340, align = "center" })
  UI.text("ROUNDS CLEARED", 150, 126, C.mist, { width = 340, align = "center" })
  UI.text(tostring(run.cleared or 0), 150, 138, C.white, { width = 340, align = "center", scale = 3 })
  if R.best then
    UI.text((R.new_best and "NEW BEST!  " or "BEST  ") .. R.best, 150, 168, R.new_best and C.gold or C.mist, { width = 340, align = "center" })
  end
  UI.text("MEDALS THIS RUN", 150, 190, C.mist, { width = 340, align = "center" })
  R.medal_row(run.medals, 268, 204, D)
  UI.keys({ { "R", "TRY AGAIN" }, { "ESC", "TITLE" } }, 236, 244)
end

-- 메달 알림(main 이 R.toast 로 넣고, 3초 뒤 사라짐)
R.toasts = {}
function R.toast(m, text, icon)
  R.toasts[#R.toasts + 1] = { m = m, text = text, t = icon and 2 or 3, icon = icon }
end
function R.update_toasts(dt)
  for i = #R.toasts, 1, -1 do
    R.toasts[i].t = R.toasts[i].t - dt
    if R.toasts[i].t <= 0 then table.remove(R.toasts, i) end
  end
end
function R.draw_toasts()
  for i, t in ipairs(R.toasts) do
    local y = 34 + (i - 1) * 28
    local w = UI.width(t.text) + 40
    local x = math.floor(320 - w / 2)
    UI.panel(x, y, w, 24, t.icon and "dark" or "gold", math.min(1, t.t))
    if t.icon then UI.icon(t.icon, x + 9, y + 8) else medal(t.m, x + 9, y + 8) end
    UI.text(t.text, x + 22, y + 8, C.white, { alpha = math.min(1, t.t) })
  end
end

-- 타이틀(모드 고르기)
function R.TITLE_ITEMS(D)
  return {
    { "STAGE MODE", "5 WAVES. BEAT THEM ALL TO WIN." },
    { "ENDLESS MODE", "BOSS EVERY " .. D.endless.boss_every .. " ROUNDS. DRAFT UPGRADES, EARN MEDALS." },
    { "TEST MAP", "SPAWN ANY CHARACTER AND WATCH IT FIGHT." },
  }
end

-- 타이틀 메뉴 칸 위치(클릭용)
function R.title_rects()
  local t = {}
  for i = 1, 3 do t[i] = { x = 170, y = 98 + (i - 1) * 44, w = 300, h = 40 } end
  return t
end

function R.draw_title(sel, save, D)
  love.graphics.clear(C.ink[1], C.ink[2], C.ink[3])
  -- 바닥 무늬(어두운 체크)
  UI.set(C.night)
  for ty = 0, 359, 16 do
    for tx = 0, 639, 16 do
      if ((tx + ty) / 16) % 2 == 0 then UI.rect(tx, ty, 16, 16) end
    end
  end
  -- 제목
  local title = "SLOT FIELD"
  UI.text(title, 0, 40, C.gold, { width = 640, align = "center", scale = 4 })
  UI.text("SPIN THE REELS. SUMMON THE ARMY. SURVIVE.", 0, 78, C.lilac, { width = 640, align = "center" })
  -- 영웅·유닛 그림
  local hero = sprite(D.hero.sprite or D.hero.id)
  if hero then
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(hero, 92, 230, 0, 3, 3, math.floor(hero:getWidth() / 2), hero:getHeight())
  end
  local boss = sprite("golem")
  if boss then
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(boss, 556, 240, 0, -2, 2, math.floor(boss:getWidth() / 2), boss:getHeight())
  end
  for i, it in ipairs(R.TITLE_ITEMS(D)) do
    local y = 98 + (i - 1) * 44
    local on = i == sel
    UI.panel(170, y, 300, 40, on and "gold" or "wood")
    UI.text((on and "> " or "") .. it[1], 184, y + 8, on and C.gold or C.white, { scale = 2 })
    UI.text(it[2], 184, y + 26, C.mist, { width = 280 })
  end
  UI.panel(200, 236, 240, 62, "dark")
  UI.icon("crown", 214, 247)
  UI.text("ENDLESS BEST  ROUND " .. (save.best or 0), 226, 247, C.white)
  UI.text("MEDALS", 214, 265, C.mist)
  R.medal_row(save.medals or {}, 214, 278, D)
  UI.keys({ { "UP/DOWN" }, { "ENTER", "START" }, { "1-3", "QUICK PICK" } }, 184, 316)
end

return R
