-- 테스트 맵: 아무 캐릭터나 골라 원하는 자리에 소환해서 싸움을 지켜본다.
-- 새 캐릭터(예: 엘프)가 실제로 어떻게 움직이고 싸우는지 게임 진행 없이 바로 확인하는 용도.
-- 골드·슬롯이 없고, 적을 다 잡아도·영웅이 죽어도 끝나지 않는다.
-- 웨이브(set_waves, 게임에서 켜면 기본 켜짐): 무한 모드와 같은 적 구성으로 라운드마다 오른쪽에서 몰려온다.
-- 아군은 웨이브 중에도 마음대로 소환. 규칙 모듈 기본은 꺼짐(테스트·기준 장면은 소환만).
local Run = require("src.core.run")
local Field = require("src.core.field")
local Endless = require("src.core.endless")

local S = {}

function S.new(seed, data)
  local run = Run.new(seed, data, "sandbox")
  local D = run.data
  local list = {}
  for _, s in ipairs(D.symbols) do
    if not s.gold then list[#list + 1] = { def = s, team = "ally" } end
  end
  for _, e in ipairs(D.enemies) do list[#list + 1] = { def = e, team = "enemy" } end
  run.sandbox = { list = list, sel = 1, god = true, paused = false, kills = {}, dmg = {}, hero_deaths = 0,
    waves = false, round = 0, next_t = 0 }
  run.bag, run.gold = {}, 0
  Field.start(run, {})
  run.phase = "fight"
  return run
end

function S.index_of(run, id)
  for i, c in ipairs(run.sandbox.list) do
    if c.def.id == id then return i end
  end
end

function S.select(run, i)
  local n = #run.sandbox.list
  run.sandbox.sel = ((i - 1) % n) + 1
end

-- i 번째 캐릭터를 필드 좌표 (x, y) 에 소환. 아군 유닛이면 영웅 편, 적이면 적 편.
function S.spawn(run, i, x, y)
  local c = run.sandbox.list[i]
  if not c then return nil end
  local F = run.data.balance.field
  x = math.max(F.margin, math.min(F.w - F.margin, x))
  y = math.max(F.margin, math.min(F.h - F.margin, y))
  local e
  if c.team == "ally" then
    e = Field.body(c.def, x, y, 1)
    Endless.set_base(e)
    Endless.refresh(run, e)
    e.hp = e.maxhp
    run.units[#run.units + 1] = e
  else
    e = Field.body(c.def, x, y, -1)
    e.boss = c.def.boss
    run.enemies[#run.enemies + 1] = e
  end
  return e
end

-- 웨이브 켜기/끄기. 켜면 잠시 뒤 다음 라운드, 끄면 아직 안 나온 적 대기열을 비운다.
function S.set_waves(run, on)
  local sb = run.sandbox
  sb.waves = on and true or false
  sb.next_t = run.data.balance.sandbox_wave_delay
  if not sb.waves then run.spawn_queue = {} end
end

-- 한 틱(Run:step 이 부름): 적이 다 사라지면 잠시 뒤 다음 라운드를 대기열에 넣는다
function S.update(run, dt)
  local sb = run.sandbox
  if not sb.waves then return end
  if #run.enemies > 0 or #run.spawn_queue > 0 then
    sb.next_t = run.data.balance.sandbox_wave_delay
    return
  end
  sb.next_t = sb.next_t - dt
  if sb.next_t <= 0 then
    sb.round = sb.round + 1
    run.spawn_queue = Endless.queue(run, sb.round)
    run.spawn_t = 0
    sb.next_t = run.data.balance.sandbox_wave_delay
  end
end

-- which: "enemy" / "ally" / "all"
function S.clear(run, which)
  if which ~= "ally" then run.enemies = {}; run.spawn_queue = {} end
  if which ~= "enemy" then run.units = {} end
  run.fx = {}
end

return S
