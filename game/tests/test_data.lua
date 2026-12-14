-- 데이터 검증 테스트. 유닛·적·웨이브를 추가하면 자동으로 같이 검사된다.
local V = require("src.core.validate")
local D = require("data")

return {
  ["데이터: 검증 오류 없음"] = function(t)
    local errs = V.check(D)
    t.ok(#errs == 0, "데이터 문제:\n      - " .. table.concat(errs, "\n      - "))
  end,

  ["데이터: 검증기가 잘못된 데이터를 잡는다"] = function(t)
    local bad = {
      symbols = { { id = "x", glyph = "X", color = { 1, 1, 1 }, weight = 0, hp = 10, atk = 1 } },
      enemies = { { id = "e", hp = 5, atk = 1 } },
      stages = { { groups = { { id = "nope", count = 1 } } } },
      balance = D.balance,
    }
    local errs = V.check(bad)
    t.ok(#errs >= 2, "잘못된 weight 와 없는 적 참조를 둘 다 잡아야 함 (잡은 수 " .. #errs .. ")")
  end,

  ["데이터: 스프라이트 파일이 있으면 정상 PNG"] = function(t)
    for _, f in ipairs(love.filesystem.getDirectoryItems("assets/sprites")) do
      if f:match("%.png$") then
        local data = love.filesystem.read("assets/sprites/" .. f)
        t.ok(data and data:sub(2, 4) == "PNG", f .. " 가 PNG 가 아님")
      end
    end
  end,

  -- 웹 빌드(love.js)는 Lua 5.1 이라 LuaJIT(창 버전)에서만 되는 문법을 쓰면 웹에서 시작하자마자 멈춘다(실제로 있었음)
  ["웹 호환: Lua 5.1 에 없는 문법(goto, //, 비트 연산)을 쓰지 않는다"] = function(t)
    local bad = {}
    local function scan(dir)
      for _, name in ipairs(love.filesystem.getDirectoryItems(dir)) do
        local path = dir == "" and name or dir .. "/" .. name
        local info = love.filesystem.getInfo(path)
        if info.type == "directory" then
          if name ~= "tests" then scan(path) end
        elseif name:match("%.lua$") then
          local n = 0
          for line in love.filesystem.lines(path) do
            n = n + 1
            local code = line:gsub("%-%-.*$", ""):gsub('"[^"]*"', '""'):gsub("'[^']*'", "''")
            if code:match("%f[%w]goto%f[^%w]") or code:match("::[%a_][%w_]*::") or code:match("//")
              or code:match("[^~=<>]~[^=]") or code:match("<<") or code:match(">>") then
              bad[#bad + 1] = path .. ":" .. n .. "  " .. line
            end
          end
        end
      end
    end
    scan("")
    t.ok(#bad == 0, "Lua 5.1 에 없는 문법:\n" .. table.concat(bad, "\n"))
  end,
}
