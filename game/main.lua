-- 진입점. 실행 방식 4가지:
--   (기본)                      직접 플레이
--   --test                      자동 테스트 (창 없음)
--   --sim <N> --out <json>      밸런스 시뮬레이터 (창 없음)
--   --shot <장면> --out <png>   장면을 띄워 스크린샷 저장 후 종료
--   --variant <배치>            화면 배치 고르기(data/layouts.lua: field / zoom / dungeon). 웹 빌드는 variant.lua 로 정함
--   --record <초> --out <폴더>  자동 플레이를 녹화(프레임 PNG). dev.py replay 가 GIF 로 묶어 UI 게임 탭에 띄운다
-- 보통은 직접 부르지 말고 `python tools/dev.py ...` 를 쓴다.
local Log = require("src.log")

local function parse(args)
  local o = {}
  local list = {}
  for _, a in ipairs(args or {}) do list[#list + 1] = a end
  if #list == 0 then for _, a in pairs(arg or {}) do list[#list + 1] = a end end
  for i, a in ipairs(list) do
    if a == "--test" then o.test = true
    elseif a == "--sim" then o.sim = tonumber(list[i + 1]) or 1000
    elseif a == "--seed" then o.seed = tonumber(list[i + 1])
    elseif a == "--shot" then o.shot = list[i + 1]
    elseif a == "--out" then o.out = list[i + 1]
    elseif a == "--bow-skill" then o.bow_skill = list[i + 1]
    elseif a == "--filter" then o.filter = list[i + 1]
    elseif a == "--endless" then o.endless = true
    elseif a == "--no-items" then o.no_items = true
    elseif a == "--variant" then o.variant = list[i + 1]
    elseif a == "--sandbox" then o.sandbox = list[i + 1] or ""
    elseif a == "--ticks" then o.ticks = tonumber(list[i + 1])
    elseif a == "--motion-act" then o.motion_act = list[i + 1] -- 모션 보기 공격 칸에 스킬 동작(slam 등)
    elseif a == "--record" then o.record = tonumber(list[i + 1]) or 12
    end
  end
  return o
end

local opts
local run
local Run, Render, Sfx
local screen = "game"   -- "title"(모드 고르기) / "game"
local title_sel = 1
local save = { best = 0, medals = {} } -- 무한 모드 최고 기록·모은 메달(save.lua 에 저장)
local SAVE_FILE = "save.lua"

local function load_save()
  if not love.filesystem.getInfo(SAVE_FILE) then return end
  local ok, t = pcall(function() return love.filesystem.load(SAVE_FILE)() end)
  if ok and type(t) == "table" then save.best, save.medals = t.best or 0, t.medals or {} end
end

local function write_save()
  local parts = {}
  for id, n in pairs(save.medals) do parts[#parts + 1] = string.format("%s=%d", id, n) end
  love.filesystem.write(SAVE_FILE, string.format("return { best = %d, medals = { %s } }\n", save.best, table.concat(parts, ", ")))
end

local function new_run(mode)
  run = Run.new(os.time(), nil, mode)
  Render.best, Render.new_best = mode == "endless" and save.best or nil, false
  Render.toasts = {}
  screen = "game"
  Log.event("start mode=%s seed=%d", mode, run.seed)
end

-- 테스트 맵: 고른 캐릭터(id)를 처음부터 골라 둔다
local function new_sandbox(id)
  local Sandbox = require("src.core.sandbox")
  local sel = run and run.sandbox and run.sandbox.sel
  local waves = true -- 게임의 테스트 맵은 일반 맵처럼 적이 나온다(V 로 끄기). 다시 시작(R)해도 켜고 끈 상태 유지
  if run and run.sandbox then waves = run.sandbox.waves end
  run = Sandbox.new(os.time())
  Sandbox.set_waves(run, waves)
  local i = id and Sandbox.index_of(run, id)
  if i or sel then Sandbox.select(run, i or sel) end
  Render.best, Render.toasts = nil, {}
  screen = "game"
  Log.event("start mode=sandbox")
end

-- 스크린샷 장면. 시드 고정이라 매번 똑같은 화면이 나온다 → 픽셀 비교 가능.
local SCENES = {
  start = function() return Run.new(42) end,
  slot = function()
    local r = Run.new(42)
    for _ = 1, 3 do r:spin() end
    return r
  end,
  endless_draft = function()
    local r = Run.new(42, nil, "endless")
    while r:spin() do end
    r:start_fight()
    local T = r.data.balance.tick
    while r.phase == "fight" do r:step(T) end
    return r
  end,
  -- 보스 라운드(5) 전투 중. 5라운드까지 가는 첫 시드를 찾아 쓴다(시드 고정이라 매번 같음)
  endless_boss = function()
    local T = Run.new(1).data.balance.tick
    for seed = 1, 200 do
      local r = Run.new(seed, nil, "endless")
      while r.round < 5 and r.phase ~= "lost" do
        if r.phase == "draft" then r:pick(1)
        elseif r.phase == "prep" then while r:spin() do end; r:start_fight()
        else r:step(T) end
      end
      if r.round == 5 and r.phase == "prep" then
        while r:spin() do end
        r:start_fight()
        for _ = 1, math.floor(5 / T) do r:step(T) end
        r.events = {}
        return r
      end
    end
  end,
  title = function() return "title" end,
  -- 모션 보기: 엘프(없으면 검사)의 동작 칸들, 1초쯤 진행(공격·맞기 몸짓이 보이는 순간)
  motion = function()
    local Sandbox, Motion = require("src.core.sandbox"), require("src.core.motion")
    local r = Sandbox.new(42)
    Sandbox.select(r, Sandbox.index_of(r, (opts.sandbox and opts.sandbox ~= "") and opts.sandbox or "elf") or 1)
    local sb = r.sandbox
    sb.motion_on = true
    sb.motion_act = opts.motion_act
    sb.motion = Motion.new(sb.list[sb.sel].def, r.data, Render.dummy_for(r, sb.sel))
    local T = r.data.balance.tick
    for _ = 1, (opts.ticks or 15) do Motion.update(sb.motion, T) end
    return r
  end,
  -- 테스트 맵: 고른 캐릭터(기본 elf, 없으면 첫 캐릭터) 2명 + 검사 1명 vs 슬라임 4·박쥐 1, 2.5초 진행
  sandbox = function()
    local Sandbox = require("src.core.sandbox")
    local r = Sandbox.new(42)
    local id = (opts.sandbox and opts.sandbox ~= "") and opts.sandbox or "elf"
    local i = Sandbox.index_of(r, id) or 1
    Sandbox.select(r, i)
    local h = r.hero
    Sandbox.spawn(r, i, h.x + 40, h.y - 30)
    Sandbox.spawn(r, i, h.x + 40, h.y + 30)
    Sandbox.spawn(r, Sandbox.index_of(r, "sword"), h.x + 20, h.y)
    for k = 1, 4 do Sandbox.spawn(r, Sandbox.index_of(r, "slime"), h.x + 220, h.y - 75 + k * 30) end
    Sandbox.spawn(r, Sandbox.index_of(r, "bat"), h.x + 260, h.y)
    local T = r.data.balance.tick
    for _ = 1, math.floor(2.5 / T) do r:step(T) end
    return r
  end,
  -- 스킬 확인: 방패병 2명 + 검사(다친 상태) vs 슬라임 무리·골렘, --ticks 만큼 진행(기본 2초)
  skills = function()
    local Sandbox = require("src.core.sandbox")
    local r = Sandbox.new(42)
    local i = Sandbox.index_of(r, "shield")
    Sandbox.select(r, i)
    local h = r.hero
    Sandbox.spawn(r, i, h.x + 80, h.y - 20)
    Sandbox.spawn(r, i, h.x + 80, h.y + 30)
    Sandbox.spawn(r, Sandbox.index_of(r, "sword"), h.x + 95, h.y + 5)
    r.units[3].hp = r.units[3].maxhp * 0.4
    local Skills = require("src.core.skills")
    Skills.init(r.units[1], r.data)
    r.units[1].sk.guard = 0.8 -- 보호가 일찍 나오게(화면 확인용)
    for k = 1, 4 do Sandbox.spawn(r, Sandbox.index_of(r, "slime"), h.x + 170, h.y - 60 + k * 24) end
    Sandbox.spawn(r, Sandbox.index_of(r, "golem"), h.x + 230, h.y)
    local T = r.data.balance.tick
    for _ = 1, (opts.ticks or 60) do r:step(T) end
    return r
  end,
  -- 궁수 스킬 확인: 궁수 4명(스킬마다 하나씩 바로 준비) vs 몰린 슬라임·골렘, --bow-skill 로 하나만 고름, --ticks 만큼 진행
  bow_skills = function()
    local Sandbox = require("src.core.sandbox")
    local Skills = require("src.core.skills")
    local r = Sandbox.new(42)
    local i = Sandbox.index_of(r, "bow")
    Sandbox.select(r, i)
    local h = r.hero
    local only = opts.bow_skill or "beam"
    Sandbox.spawn(r, i, h.x + 60, h.y)
    local u = r.units[1]
    Skills.init(u, r.data)
    for id in pairs(u.sk) do u.sk[id] = (id == only) and 0 or 999 end
    for k = 1, 4 do Sandbox.spawn(r, Sandbox.index_of(r, "slime"), h.x + 150 + (k % 2) * 10, h.y - 24 + k * 10) end
    Sandbox.spawn(r, Sandbox.index_of(r, "golem"), h.x + 200, h.y)
    local T = r.data.balance.tick
    for _ = 1, (opts.ticks or 20) do r:step(T) end
    return r
  end,
  -- 무한 모드 30라운드 이후: 가방 6칸
  bag6 = function()
    local r = Run.new(42, nil, "endless")
    r.round, r.cleared = 31, 30
    r.bag = { "potion", "bomb", "frost", "horn", "aegis" }
    return r
  end,
  -- 아이템: 가방 3칸이 차 있고, 서리·방패·폭탄을 쓴 직후
  items = function()
    local r = Run.new(42)
    r.bag = { "frost", "aegis", "bomb" }
    while r:spin() do end
    r:start_fight()
    local T = r.data.balance.tick
    for _ = 1, math.floor(4 / T) do r:step(T) end
    r:use_item(1); r:use_item(1)
    r.hero.x = r.enemies[1] and r.enemies[1].x - 30 or r.hero.x
    r:use_item(1)
    r.bag = { "potion", "reel", "pouch" }
    for _ = 1, 3 do r:step(T) end
    return r
  end,
  fight = function()
    local r = Run.new(42)
    while r:spin() do end
    r:start_fight()
    -- 3초 동안 영웅을 위로 조금 움직이며 진행(고정 간격이라 매번 같은 화면)
    local T = r.data.balance.tick
    for i = 1, math.floor(3 / T) do r:step(T, i < 20 and { dx = 0, dy = -1 } or nil) end
    return r
  end,
}

local function write_file(path, data)
  local f = assert(io.open(path, "wb"))
  f:write(data)
  f:close()
end

function love.load(args)
  opts = parse(args)
  Log.install(opts.test or opts.sim)
  Run = require("src.core.run")

  if opts.test then
    local ok = require("tests.runner").run(opts.filter)
    love.event.quit(ok and 0 or 1)
    return
  end

  if opts.sim then
    local Sim = require("src.sim")
    local res, rep
    if opts.endless then
      res = Sim.run_endless(opts.sim, opts.seed or 1, opts.no_items)
      rep = Sim.report_endless(res)
    else
      res = Sim.run(opts.sim, opts.seed or 1)
      rep = Sim.report(res)
    end
    print(rep)
    if opts.out then write_file(opts.out, Sim.json(res)) end
    love.event.quit(0)
    return
  end

  love.graphics.setDefaultFilter("nearest", "nearest")
  Render = require("src.render")
  local okv, built = pcall(require, "variant") -- 웹 빌드가 넣어 주는 파일
  local variant = opts.variant or (okv and built) or "field"
  if not Render.set_layout(variant) then io.stderr:write("알 수 없는 화면 배치: " .. tostring(variant) .. "\n") end
  Sfx = require("src.sfx")

  if opts.record then
    run = Run.new(42)
    while run:spin() do end
    run:start_fight()
    return
  end

  if opts.shot then
    local make = SCENES[opts.shot]
    if not make then
      io.stderr:write("알 수 없는 장면: " .. tostring(opts.shot) .. "\n")
      love.event.quit(2)
      return
    end
    run = make()
    if run == "title" then run = nil; screen = "title" end -- 장면은 빈 기록으로(매번 같은 화면)
    return
  end

  load_save()
  screen = "title"
  local oks, start = pcall(require, "start") -- 웹 '테스트 맵' 빌드가 넣어 주는 파일
  local sb = opts.sandbox or (oks and type(start) == "table" and start.sandbox) or nil
  if sb then new_sandbox(sb) end -- 바로 테스트 맵으로(통제 UI '테스트 맵에서 보기')
end

local frame = 0
local rec_t, rec_n = 0, 0

-- 녹화용 자동 조종: 영웅이 8자 모양으로 돌아다니고, 준비 단계면 알아서 돌리고 싸운다
local function autopilot(r, t)
  if r.phase == "prep" then
    while r:spin() do end
    r:start_fight()
  end
  return { dx = math.cos(t * 0.9), dy = math.sin(t * 1.8) }
end

local function record_frame()
  local T = run.data.balance.tick
  if run.hitstop and run.hitstop > 0 then -- 녹화에도 히트스톱(멈칫)이 보이게
    run.hitstop = run.hitstop - T
  else
    run:step(T, autopilot(run, rec_t))
  end
  rec_t = rec_t + T
  frame = frame + 1
  if frame % 2 == 0 then
    rec_n = rec_n + 1
    local n, last = rec_n, rec_t >= opts.record or run.phase == "won" or run.phase == "lost"
    love.graphics.captureScreenshot(function(img)
      write_file(string.format("%s/f%04d.png", opts.out, n), img:encode("png"):getString())
      if last then love.event.quit(0) end
    end)
    if last then opts.record_done = true end
  end
end

function love.draw()
  if screen == "title" and not opts.record then
    Render.draw_title(title_sel, save, require("data"))
  elseif run then
    Render.draw(run)
  end
  if opts.record then
    if not opts.record_done then record_frame() end
    return
  end
  if opts.shot then
    frame = frame + 1
    if frame == 2 then
      love.graphics.captureScreenshot(function(img)
        write_file(opts.out, img:encode("png"):getString())
        love.event.quit(0)
      end)
    end
  end
end

-- 무한 모드: 새 메달 알림, 끝나면 기록 저장
local function endless_events()
  local D = run.data
  for _, ev in ipairs(run.events) do
    if ev.kind == "item" then
      local it = D.items_by_id[ev.id]
      Render.toast(nil, "GOT " .. it.name, it.icon)
    elseif ev.kind == "bag_full" then
      local it = D.items_by_id[ev.id]
      Render.toast(nil, "BAG FULL - " .. it.name .. " LOST", it.icon)
    elseif ev.kind == "bag_grow" then
      Render.toast(nil, "BAG UPGRADED! " .. ev.size .. " SLOTS", "unit")
    elseif ev.kind == "medal" then
      for _, m in ipairs(D.endless.medals) do
        if m.id == ev.id then Render.toast(m, m.name .. " MEDAL!  round " .. ev.round) end
      end
      save.medals[ev.id] = (save.medals[ev.id] or 0) + 1
      Sfx.play("win")
    end
  end
  if #run.events > 0 then run.events = {}; if run.endless then write_save() end end
  if run.endless and run.phase == "lost" and not run.saved then
    run.saved = true
    if (run.cleared or 0) > save.best then
      save.best = run.cleared
      Render.new_best = true
    end
    Render.best = save.best
    write_save()
  end
end

function love.update(dt)
  if Render then Render.update_toasts(dt) end
  if screen == "title" or not run or opts.shot or opts.record then return end
  local before = run.phase
  local k = love.keyboard.isDown
  local input = {
    dx = ((k("d") or k("right")) and 1 or 0) - ((k("a") or k("left")) and 1 or 0),
    dy = ((k("s") or k("down")) and 1 or 0) - ((k("w") or k("up")) and 1 or 0),
  }
  if run.sandbox then
    local sb = run.sandbox
    if sb.motion_on then -- 모션 보기: 필드는 멈추고 동작만 반복
      local Motion = require("src.core.motion")
      local def = sb.list[sb.sel].def
      if not sb.motion or sb.motion.def ~= def then sb.motion = Motion.new(def, run.data, Render.dummy_for(run, sb.sel)) end
      if not sb.paused then Motion.update(sb.motion, math.min(dt, 0.1) * (sb.slow and 0.25 or 1)) end
      return
    end
    if sb.paused then return end
  end
  local speed = (run.sandbox and run.sandbox.slow) and 0.25 or 1
  if run.hitstop and run.hitstop > 0 then -- 히트스톱: 한 방이 들어간 순간 화면 전체가 잠깐 멈춘다(화면만, 승부 무관)
    run.hitstop = run.hitstop - dt * speed
    return
  end
  run:step(math.min(dt, 0.1) * speed, input)
  endless_events()
  if before ~= run.phase then
    Log.event("phase %s -> %s (wave %d)", before, run.phase, run.wave)
    if run.phase == "won" then Sfx.play("win") elseif run.phase == "lost" then Sfx.play("lose") end
  end
end

local function use_item(i)
  local it, why = run:use_item(i)
  if it then
    Log.event("item %s (phase %s)", it.id, run.phase)
    Sfx.play(it.kind == "bomb" and "fight" or "line")
  elseif why == "not_now" then
    Sfx.play("spin")
  end
end

local function pick(i)
  local up = run:pick(i)
  if up then
    Log.event("pick %s (round %d)", up.id, run.round)
    Sfx.play("line")
  end
end

local function inside(r, gx, gy)
  return gx >= r.x and gx <= r.x + r.w and gy >= r.y and gy <= r.y + r.h
end

local function start_menu(i)
  if i == 1 then new_run("stage") elseif i == 2 then new_run("endless") elseif i == 3 then new_sandbox() end
end

-- 테스트 맵 클릭: 고르기 판이면 고르고, 필드면 그 자리에 소환(Shift 누르면 5명)
local function sandbox_click(gx, gy)
  local Sandbox = require("src.core.sandbox")
  for i, r in ipairs(Render.palette_rects(run)) do
    if inside(r, gx, gy) then Sandbox.select(run, i); Sfx.play("spin"); return end
  end
  local fx, fy = Render.to_field(run, gx, gy)
  if not fx then return end
  local n = (love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")) and 5 or 1
  for k = 1, n do
    local a = (k - 1) / n * math.pi * 2
    local off = n > 1 and 14 or 0
    Sandbox.spawn(run, run.sandbox.sel, fx + math.cos(a) * off, fy + math.sin(a) * off)
  end
  Sfx.play("line")
end

function love.mousepressed(x, y, button)
  if button ~= 1 then return end
  local gx, gy = Render.to_game(x, y)
  if screen == "title" then
    for i, r in ipairs(Render.title_rects()) do
      if inside(r, gx, gy) then title_sel = i; start_menu(i) end
    end
    return
  end
  if screen ~= "game" or not run then return end
  if run.sandbox then sandbox_click(gx, gy); return end
  if run.phase == "prep" or run.phase == "fight" then
    for i, r in ipairs(Render.bag_rects(run)) do
      if gx >= r.x and gx <= r.x + r.w and gy >= r.y and gy <= r.y + r.h then use_item(i) end
    end
    return
  end
  if run.phase ~= "draft" then return end
  for i, r in ipairs(Render.card_rects(#run.offer)) do
    if gx >= r.x and gx <= r.x + r.w and gy >= r.y and gy <= r.y + r.h then pick(i) end
  end
end

function love.keypressed(key)
  if opts.shot or opts.record then return end
  if screen == "title" then
    if key == "up" or key == "w" then title_sel = math.max(1, title_sel - 1)
    elseif key == "down" or key == "s" then title_sel = math.min(3, title_sel + 1)
    elseif key == "1" or key == "2" or key == "3" then start_menu(tonumber(key))
    elseif key == "return" or key == "kpenter" or key == "space" then start_menu(title_sel)
    elseif key == "escape" then love.event.quit() end
    return
  end
  if not run then return end
  if run.sandbox then
    local Sandbox, sb = require("src.core.sandbox"), run.sandbox
    local n = tonumber(key)
    if n and n >= 1 and n <= #sb.list then Sandbox.select(run, n)
    elseif key == "q" then Sandbox.select(run, sb.sel - 1)
    elseif key == "e" then Sandbox.select(run, sb.sel + 1)
    elseif key == "c" then Sandbox.clear(run, "enemy")
    elseif key == "x" then Sandbox.clear(run, "ally")
    elseif key == "g" then sb.god = not sb.god
    elseif key == "v" then Sandbox.set_waves(run, not sb.waves) -- 적 웨이브 켜기/끄기
    elseif key == "p" or key == "space" then sb.paused = not sb.paused
    elseif key == "m" then sb.motion_on = not sb.motion_on
    elseif key == "t" then sb.slow = not sb.slow -- 느리게(1/4)
    elseif key == "o" then sb.onion = not sb.onion -- 어니언 스킨(모션 보기)
    elseif key == "n" and sb.motion_on then -- 공격 칸에 보일 동작 바꾸기: 공격 → 스킬들(slam·dash·guard …) → 공격
      local def = sb.list[sb.sel] and sb.list[sb.sel].def
      local an = def and run.data.anims[def.sprite or def.id] or {}
      local list = { "attack" }
      local extras = {}
      for k in pairs(an) do
        if k ~= "idle" and k ~= "walk" and k ~= "attack" and k ~= "hit" then extras[#extras + 1] = k end
      end
      table.sort(extras)
      for _, k in ipairs(extras) do list[#list + 1] = k end
      local cur = 1
      for i, k in ipairs(list) do if k == (sb.motion_act or "attack") then cur = i end end
      sb.motion_act = list[cur % #list + 1]
    elseif key == "f" and sb.paused then -- 멈춘 상태에서 한 칸(1/30초)씩
      local T = run.data.balance.tick
      if sb.motion_on and sb.motion then require("src.core.motion").update(sb.motion, T) else run:step(T) end
    elseif key == "r" then new_sandbox()
    elseif key == "escape" then screen = "title" end
    return
  end
  if run.phase == "draft" then
    local n = tonumber(key)
    if n then pick(n) end
    return
  end
  local n = tonumber(key)
  if n == 0 then n = 10 end
  if n and (run.phase == "prep" or run.phase == "fight") then
    use_item(n)
    endless_events()
    return
  end
  if key == "space" then
    local ok, lines = run:spin()
    if ok then
      Log.event("spin lines=%d gold=%d", #lines, run.gold)
      Sfx.play(#lines > 0 and "line" or "spin")
    end
  elseif key == "return" or key == "kpenter" then
    if run:start_fight() then Sfx.play("fight") end
  elseif key == "r" then
    new_run(run.mode)
  elseif key == "escape" then
    screen = "title"
  end
end
