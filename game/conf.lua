-- LÖVE 설정. --test / --sim 일 때는 창 없이(헤드리스) 실행한다.
local function has(flag)
  for _, a in pairs(arg or {}) do
    if a == flag then return true end
  end
  return false
end

function love.conf(t)
  t.identity = "game-harness"      -- 저장 폴더 이름 (%APPDATA%\LOVE\game-harness)
  t.version = "11.5"
  t.window.title = "Slot Harness Sample"
  t.window.width = 640
  t.window.height = 360
  t.window.vsync = 1

  if has("--test") or has("--sim") then
    t.window = nil
    t.modules.window = false
    t.modules.graphics = false
    t.modules.audio = false
    t.modules.sound = false
    t.modules.joystick = false
    t.modules.physics = false
  end
end
