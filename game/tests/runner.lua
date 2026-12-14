-- 아주 작은 테스트 실행기. tests/test_*.lua 파일은 { ["테스트 이름"] = function(t) ... end } 를 돌려준다.
-- t.eq(실제, 기대, 메시지) / t.ok(조건, 메시지) / t.near(a, b, 오차, 메시지)
local Runner = {}

local function fail(msg) error({ test_failure = true, msg = msg }, 3) end

local T = {}
function T.ok(cond, msg) if not cond then fail(msg or "조건이 거짓") end end
function T.eq(a, b, msg)
  if a ~= b then fail(string.format("%s: 기대 %s, 실제 %s", msg or "값 다름", tostring(b), tostring(a))) end
end
function T.near(a, b, eps, msg)
  if math.abs(a - b) > eps then fail(string.format("%s: 기대 %s±%s, 실제 %s", msg or "값 차이", tostring(b), tostring(eps), tostring(a))) end
end

function Runner.run(filter)
  local files = love.filesystem.getDirectoryItems("tests")
  table.sort(files)
  local pass, failed, failures = 0, 0, {}
  for _, f in ipairs(files) do
    if f:match("^test_.*%.lua$") then
      local mod = "tests." .. f:gsub("%.lua$", "")
      local ok_load, suite = pcall(require, mod)
      if not ok_load then
        failed = failed + 1
        failures[#failures + 1] = mod .. " 불러오기 실패: " .. tostring(suite)
      else
        local names = {}
        for name in pairs(suite) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
          local full = mod .. " :: " .. name
          if not filter or full:find(filter, 1, true) then
            local ok, err = xpcall(function() suite[name](T) end, function(e)
              if type(e) == "table" and e.test_failure then return e.msg end
              return debug.traceback(tostring(e), 2)
            end)
            if ok then
              pass = pass + 1
              print("PASS  " .. full)
            else
              failed = failed + 1
              print("FAIL  " .. full)
              failures[#failures + 1] = full .. "\n      " .. tostring(err)
            end
          end
        end
      end
    end
  end
  print(string.rep("-", 60))
  for _, f in ipairs(failures) do print("실패: " .. f) end
  print(string.format("결과: 통과 %d / 실패 %d", pass, failed))
  return failed == 0 and pass > 0
end

return Runner
