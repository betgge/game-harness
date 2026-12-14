-- 시드 고정 난수 (Park-Miller). 같은 시드 = 같은 결과 → 테스트·시뮬·스크린샷이 재현된다.
-- 게임 로직에서는 math.random 대신 반드시 이것만 쓴다.
local Rng = {}
Rng.__index = Rng

local M = 2147483647

function Rng.new(seed)
  local s = math.floor(seed or 1) % M
  if s <= 0 then s = s + 1 end
  return setmetatable({ s = s }, Rng)
end

function Rng:next()
  self.s = (self.s * 16807) % M
  return self.s
end

-- [0, 1)
function Rng:float()
  return (self:next() - 1) / (M - 1)
end

-- [a, b] 정수
function Rng:int(a, b)
  return a + math.floor(self:float() * (b - a + 1))
end

function Rng:chance(p)
  return self:float() < p
end

-- list 의 각 항목에서 key(기본 "weight") 값을 가중치로 하나 고른다.
function Rng:weighted(list, key)
  key = key or "weight"
  local total = 0
  for _, item in ipairs(list) do total = total + item[key] end
  local r = self:float() * total
  for _, item in ipairs(list) do
    r = r - item[key]
    if r < 0 then return item end
  end
  return list[#list]
end

return Rng
