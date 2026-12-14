-- 데이터 묶음. require("data") 하면 전부 + id 색인을 돌려준다.
local D = {
  hero = require("data.hero"),
  symbols = require("data.symbols"),
  enemies = require("data.enemies"),
  stages = require("data.stages"),
  balance = require("data.balance"),
  endless = require("data.endless"),
  upgrades = require("data.upgrades"),
  items = require("data.items"),
  feel = require("data.feel"),
  anims = require("data.anims"),
  skills = require("data.skills"),
}

-- 통제 UI(그림 탭 '캐릭터 역할')에서 정한 캐릭터: data/roster.lua (tools/roster.py 가 art/roster.json 으로 만듦)
local ok, roster = pcall(require, "data.roster")
if not ok then
  if not tostring(roster):find("not found", 1, true) then error(roster) end -- 파일이 깨졌으면 숨기지 않고 알린다
  roster = {}
end
for _, r in ipairs(roster) do
  if r.role == "unit" then
    D.symbols[#D.symbols + 1] = r.def
  elseif r.role == "enemy" then
    D.enemies[#D.enemies + 1] = r.def
    if r.boss_round then
      D.endless.boss_pool = D.endless.boss_pool or { D.endless.boss.id }
      D.endless.boss_pool[#D.endless.boss_pool + 1] = r.def.id
    elseif r.pool then
      D.endless.pool[#D.endless.pool + 1] = { id = r.def.id, weight = r.pool.weight, from_round = r.pool.from_round }
    end
  elseif r.role == "hero" then
    for k, v in pairs(r.def) do D.hero[k] = v end
  end
end
D.roster = roster

local function index(list)
  local t = {}
  for _, v in ipairs(list) do t[v.id] = v end
  return t
end

D.symbols_by_id = index(D.symbols)
D.enemies_by_id = index(D.enemies)
D.upgrades_by_id = index(D.upgrades)
D.items_by_id = index(D.items)

return D
