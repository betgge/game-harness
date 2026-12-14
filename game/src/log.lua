-- 오류 로그. 게임이 튕기면 저장 폴더(%APPDATA%\LOVE\game-harness\logs)에 crash-*.txt 를 남긴다.
-- 유저에게 이 파일을 받아 클로드에게 주면 원인을 바로 찾을 수 있다.
-- 진행 기록(session.txt)도 남겨서 "무엇을 하다가" 튕겼는지 알 수 있게 한다.
local Log = {}
local headless = false
local recent = {}

local function stamp()
  return os.date("%Y%m%d-%H%M%S")
end

function Log.event(fmt, ...)
  local line = string.format("[%s] " .. fmt, os.date("%H:%M:%S"), ...)
  recent[#recent + 1] = line
  if #recent > 50 then table.remove(recent, 1) end
end

function Log.install(is_headless)
  headless = is_headless
  love.filesystem.createDirectory("logs")
  local original = love.errorhandler
  love.errorhandler = function(msg)
    local trace = debug.traceback(tostring(msg), 2)
    local body = table.concat({
      "CRASH " .. os.date("%Y-%m-%d %H:%M:%S"),
      "OS: " .. (love.system and love.system.getOS() or "?"),
      "",
      trace,
      "",
      "--- 최근 진행 기록 ---",
      table.concat(recent, "\n"),
    }, "\n")
    pcall(love.filesystem.write, "logs/crash-" .. stamp() .. ".txt", body)
    io.stderr:write(body .. "\n")
    io.stderr:flush()
    if headless then os.exit(1) end
    -- 원래 오류 화면(웹 엔진 등에서 없을 수 있음 → 그땐 기본 처리에 맡김)
    local fallback = original or love.errhand
    if fallback and fallback ~= love.errorhandler then return fallback(msg) end
  end
end

return Log
