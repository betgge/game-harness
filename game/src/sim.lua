-- 밸런스 시뮬레이터: 자동 플레이로 N판을 돌려 승률·도달 웨이브·소환 분포를 뽑는다.
local Run = require("src.core.run")

local Sim = {}

local function json(v, ind)
  ind = ind or ""
  local t = type(v)
  if t == "table" then
    local is_arr = #v > 0
    local parts = {}
    if is_arr then
      for _, x in ipairs(v) do parts[#parts + 1] = json(x, ind .. "  ") end
      return "[" .. table.concat(parts, ", ") .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
      parts[#parts + 1] = ind .. "  \"" .. k .. "\": " .. json(v[k], ind .. "  ")
    end
    if #parts == 0 then return "{}" end
    return "{\n" .. table.concat(parts, ",\n") .. "\n" .. ind .. "}"
  elseif t == "string" then
    return "\"" .. v:gsub("\\", "\\\\"):gsub("\"", "\\\"") .. "\""
  elseif t == "number" then
    if v ~= v then return "null" end
    if v == math.floor(v) then return string.format("%d", v) end
    return string.format("%.4f", v)
  elseif t == "boolean" then
    return tostring(v)
  end
  return "null"
end
Sim.json = json

function Sim.run(n, seed0)
  seed0 = seed0 or 1
  local D = require("data")
  local res = {
    runs = n, wins = 0, timeouts = 0,
    reached_wave = {}, lost_at_wave = {},
    summons = {}, elites = 0, absorbs = 0,
    avg_spins = 0, avg_lines_per_spin = 0, avg_final_gold = 0,
  }
  for w = 1, #D.stages do res.reached_wave[w] = 0; res.lost_at_wave[w] = 0 end
  local spins, lines = 0, 0
  for i = 1, n do
    local run = Run.new(seed0 + i, D)
    local phase = run:autoplay()
    if phase == "won" then res.wins = res.wins + 1 else res.lost_at_wave[run.wave] = res.lost_at_wave[run.wave] + 1 end
    if run.stats.timeout then res.timeouts = res.timeouts + 1 end
    for w = 1, run.wave do res.reached_wave[w] = res.reached_wave[w] + 1 end
    for id, c in pairs(run.stats.summons) do res.summons[id] = (res.summons[id] or 0) + c end
    res.elites = res.elites + run.stats.elites
    res.absorbs = res.absorbs + run.stats.absorbs
    spins = spins + run.stats.spins
    lines = lines + run.stats.lines
    res.avg_final_gold = res.avg_final_gold + run.gold / n
  end
  res.win_rate = res.wins / n
  res.avg_spins = spins / n
  res.avg_lines_per_spin = spins > 0 and lines / spins or 0
  return res
end

-- 무한 모드: 죽을 때까지 자동 플레이. 깬 라운드 분포·메달 확률·강화 카드별 성적
function Sim.run_endless(n, seed0, no_items)
  seed0 = seed0 or 1
  local D = require("data")
  local res = { mode = "endless", runs = n, timeouts = 0, rounds = {}, boss_deaths = 0,
    medal_runs = {}, pick_count = {}, pick_round_sum = {}, avg_round = 0 }
  for i = 1, n do
    local run = Run.new(seed0 + i, D, "endless")
    if no_items then run.use_items = false end
    run:autoplay(50000000)
    res.items_used = (res.items_used or 0) + (run.stats.items_used or 0) / n
    local r = run.cleared or 0
    res.rounds[#res.rounds + 1] = r
    res.avg_round = res.avg_round + r / n
    if run.stats.timeout then res.timeouts = res.timeouts + 1 end
    if run:is_boss_round() then res.boss_deaths = res.boss_deaths + 1 end
    for id, c in pairs(run.medals) do
      if c > 0 then res.medal_runs[id] = (res.medal_runs[id] or 0) + 1 end
    end
    for id in pairs(run.picks) do
      res.pick_count[id] = (res.pick_count[id] or 0) + 1
      res.pick_round_sum[id] = (res.pick_round_sum[id] or 0) + r
    end
  end
  table.sort(res.rounds)
  local function pct(q) return res.rounds[math.max(1, math.ceil(q * n))] end
  res.median, res.p75, res.p90, res.max = pct(0.5), pct(0.75), pct(0.9), res.rounds[n]
  res.reach = {}
  for _, m in ipairs(D.endless.medals) do
    res.reach[m.id] = (res.medal_runs[m.id] or 0) / n
  end
  res.upgrades = {}
  for _, u in ipairs(D.upgrades) do
    local c = res.pick_count[u.id] or 0
    res.upgrades[#res.upgrades + 1] = { id = u.id, picked = c / n, avg_round = c > 0 and res.pick_round_sum[u.id] / c or 0 }
  end
  return res
end

function Sim.report_endless(res)
  local D = require("data")
  local out = {}
  out[#out + 1] = string.format("  items used per run: %.1f", res.items_used or 0)
  out[#out + 1] = string.format("ENDLESS runs=%d avg_round=%.1f median=%d p75=%d p90=%d max=%d timeouts=%d boss_round_deaths=%.0f%%",
    res.runs, res.avg_round, res.median, res.p75, res.p90, res.max, res.timeouts, res.boss_deaths / res.runs * 100)
  for _, m in ipairs(D.endless.medals) do
    out[#out + 1] = string.format("  medal %-8s (round %3d): %5.1f%% of runs", m.id, m.every, res.reach[m.id] * 100)
  end
  out[#out + 1] = "  upgrade        picked  avg_round_when_picked"
  local ups = {}
  for _, u in ipairs(res.upgrades) do ups[#ups + 1] = u end
  table.sort(ups, function(a, b) return a.avg_round > b.avg_round end)
  for _, u in ipairs(ups) do
    out[#out + 1] = string.format("  %-14s %5.0f%%  %6.1f", u.id, u.picked * 100, u.avg_round)
  end
  return table.concat(out, "\n")
end

function Sim.report(res)
  local D = require("data")
  local out = {}
  out[#out + 1] = string.format("SIM runs=%d win_rate=%.1f%% timeouts=%d avg_spins=%.1f lines/spin=%.2f",
    res.runs, res.win_rate * 100, res.timeouts, res.avg_spins, res.avg_lines_per_spin)
  for w = 1, #D.stages do
    out[#out + 1] = string.format("  wave %d: reached %5.1f%%  lost here %5.1f%%",
      w, res.reached_wave[w] / res.runs * 100, res.lost_at_wave[w] / res.runs * 100)
  end
  return table.concat(out, "\n")
end

return Sim
