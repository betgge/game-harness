-- 3x3 슬롯: 돌리기와 줄 판정. love.* 를 쓰지 않는 순수 로직.
local Slot = {}

-- 가로 3, 세로 3, 대각 2 = 8줄. 각 칸은 {행, 열}
Slot.LINES = {
  { { 1, 1 }, { 1, 2 }, { 1, 3 } },
  { { 2, 1 }, { 2, 2 }, { 2, 3 } },
  { { 3, 1 }, { 3, 2 }, { 3, 3 } },
  { { 1, 1 }, { 2, 1 }, { 3, 1 } },
  { { 1, 2 }, { 2, 2 }, { 3, 2 } },
  { { 1, 3 }, { 2, 3 }, { 3, 3 } },
  { { 1, 1 }, { 2, 2 }, { 3, 3 } },
  { { 1, 3 }, { 2, 2 }, { 3, 1 } },
}

function Slot.spin(rng, symbols)
  local grid = {}
  for r = 1, 3 do
    grid[r] = {}
    for c = 1, 3 do
      grid[r][c] = rng:weighted(symbols).id
    end
  end
  return grid
end

-- 같은 그림 3개가 맞은 줄 목록: { {index=줄번호, id=심볼id}, ... }
function Slot.lines(grid)
  local out = {}
  for i, line in ipairs(Slot.LINES) do
    local a = grid[line[1][1]][line[1][2]]
    local b = grid[line[2][1]][line[2][2]]
    local c = grid[line[3][1]][line[3][2]]
    if a == b and b == c then
      out[#out + 1] = { index = i, id = a }
    end
  end
  return out
end

return Slot
