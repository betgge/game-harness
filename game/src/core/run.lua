-- 한 판(run)의 상태와 규칙. love.* 를 쓰지 않는다 → 테스트·시뮬레이터가 그대로 돌릴 수 있다.
-- 단계(phase): "prep"(슬롯 돌려 유닛 소환) → "fight"(필드 실시간 전투, 플레이어는 영웅을 움직임) → 다음 웨이브 … → "won" / "lost"
-- mode = "stage"(웨이브 5개) / "endless"(죽을 때까지. 라운드를 깨면 "draft" 단계에서 강화 카드 3장 중 1장 선택)
local Rng = require("src.core.rng")
local Slot = require("src.core.slot")
local Field = require("src.core.field")
local Endless = require("src.core.endless")
local Items = require("src.core.items")

local Run = {}
Run.__index = Run

function Run.new(seed, data, mode)
  data = data or require("data")
  local B = data.balance
  local hero = Field.body(data.hero, 0, 0, 1)
  mode = mode or "stage"
  local self = setmetatable({
    data = data,
    seed = seed,
    mode = mode,
    endless = mode == "endless",
    round = 1,
    offer = nil,
    picks = {},
    medals = {},
    events = {},
    bag = {},       -- 가방(아이템 id 목록)
    buffs = {},     -- 지속 효과 남은 시간: freeze / rally / shield
    mods = { atk = {}, hp = {}, cd = {}, range = {}, max_units = 0, spin_cost = 0, gold = 0 },
    rng = Rng.new(seed),
    gold = mode == "endless" and data.endless.start_gold or B.start_gold,
    hero = hero,
    wave = 1,
    units = {},
    enemies = {},
    spawn_queue = {},
    fx = {},
    phase = "prep",
    grid = nil,
    last_lines = {},
    tick_acc = 0,
    wave_time = 0,
    stats = { spins = 0, lines = 0, summons = {}, elites = 0, absorbs = 0, kills = 0, unit_deaths = 0 },
  }, Run)
  Field.start(self) -- 준비 단계에서도 필드에 영웅·유닛이 서 있게
  self.enemies, self.spawn_queue = {}, {}
  for _ = 1, B.start_items do Items.grant(self) end
  self.events = {}
  return self
end

function Run:summon(sym)
  local B = self.data.balance
  local elite = self.rng:chance(B.elite_chance)
  local unit = Field.body(sym, 0, 0, 1, elite and B.elite_mult or 1)
  unit.elite = elite
  Endless.set_base(unit)
  self.stats.summons[sym.id] = (self.stats.summons[sym.id] or 0) + 1
  if elite then self.stats.elites = self.stats.elites + 1 end

  if #self.units >= self:max_units() then
    -- 가장 약한 유닛을 흡수
    local wi, weakest = 1, self.units[1]
    for i, u in ipairs(self.units) do
      if u.atk + u.maxhp < weakest.atk + weakest.maxhp then wi, weakest = i, u end
    end
    -- 흡수는 기본 능력치끼리(강화가 두 번 붙지 않게)
    unit.base.atk = unit.base.atk + math.floor(weakest.base.atk * B.absorb_ratio)
    unit.base.maxhp = unit.base.maxhp + math.floor(weakest.base.maxhp * B.absorb_ratio)
    unit.maxhp = unit.base.maxhp
    table.remove(self.units, wi)
    self.stats.absorbs = self.stats.absorbs + 1
  end
  unit.hp = unit.maxhp
  Endless.refresh(self, unit)
  unit.hp = unit.maxhp
  local F = B.field
  self.units[#self.units + 1] = unit
  -- 영웅 둘레에 고르게 다시 세운다(겹치지 않게)
  for i, u in ipairs(self.units) do
    local a = (i - 1) / #self.units * math.pi * 2
    u.x = self.hero.x + math.cos(a) * F.formation
    u.y = self.hero.y + math.sin(a) * F.formation * 0.7
  end
  return unit
end

function Run:max_units()
  return self.data.balance.max_units + self.mods.max_units
end

function Run:spin_cost()
  return math.max(1, self.data.balance.spin_cost - self.mods.spin_cost)
end

-- 슬롯 한 번 돌리기. 성공하면 true, 맞은 줄 목록
function Run:spin()
  if self.phase ~= "prep" or self.gold < self:spin_cost() then return false end
  self.gold = self.gold - self:spin_cost()
  self.grid = Slot.spin(self.rng, self.data.symbols)
  self.last_lines = Slot.lines(self.grid)
  self.stats.spins = self.stats.spins + 1
  for _, line in ipairs(self.last_lines) do
    self.stats.lines = self.stats.lines + 1
    local sym = self.data.symbols_by_id[line.id]
    if sym.gold then
      self.gold = self.gold + sym.gold
    else
      self:summon(sym)
    end
  end
  return true, self.last_lines
end

function Run:can_spin()
  return self.phase == "prep" and self.gold >= self:spin_cost()
end

function Run:start_fight()
  if self.phase ~= "prep" then return false end
  Field.start(self, self.endless and Endless.queue(self, self.round) or nil)
  self.buffs = {}
  self.phase = "fight"
  self.tick_acc = 0
  return true
end

-- 무한 모드: 라운드를 깸 → 메달 → 보상·회복 → 강화 카드 고르기
function Run:end_round()
  local C = self.data.endless
  local r = self.round
  for _, id in ipairs(Endless.medals_for(self.data, r)) do
    self.medals[id] = (self.medals[id] or 0) + 1
    self.events[#self.events + 1] = { kind = "medal", id = id, round = r }
  end
  self.gold = self.gold + math.floor(C.round_reward + r * C.reward_growth) + self.mods.gold
  local h = self.hero
  h.hp = math.min(h.maxhp, h.hp + math.floor(h.maxhp * C.heal_between_rounds))
  for _, u in ipairs(self.units) do
    u.hp = math.min(u.maxhp, u.hp + math.floor(u.maxhp * C.heal_between_rounds))
  end
  local before = self:bag_size()
  self.cleared = r
  if self:bag_size() > before then
    self.events[#self.events + 1] = { kind = "bag_grow", size = self:bag_size() }
  end
  self.buffs = {}
  for _ = 1, self.data.balance.items_per_clear do Items.grant(self) end
  self.offer = Endless.offer(self)
  self.phase = "draft"
end

-- 강화 카드 고르기(1~3). 고르면 다음 라운드 준비 단계로
function Run:pick(i)
  if self.phase ~= "draft" or not self.offer or not self.offer[i] then return false end
  local up = self.data.upgrades_by_id[self.offer[i]]
  Endless.apply(self, up)
  self.offer = nil
  self.round = self.round + 1
  self.phase = "prep"
  if self.round > self.data.endless.max_rounds then
    self.phase = "lost"
    self.stats.timeout = true
  end
  return up
end

-- 가방 칸 수: 처음 bag_size, 깬 라운드(스테이지 모드는 웨이브) bag_grow_every 마다 +1, 최대 bag_max
function Run:bag_size()
  local B = self.data.balance
  local cleared = self.endless and (self.cleared or 0) or (self.wave - 1)
  return math.min(B.bag_max, B.bag_size + math.floor(cleared / B.bag_grow_every))
end

-- 가방 i 번째 아이템 쓰기
function Run:use_item(i)
  return Items.use(self, i)
end

function Run:is_boss_round()
  return self.endless and Endless.is_boss_round(self.data, self.round)
end

function Run:end_wave()
  if self.endless then return self:end_round() end
  local B = self.data.balance
  if self.wave >= #self.data.stages then
    self.phase = "won"
    return
  end
  self.wave = self.wave + 1
  self.gold = self.gold + B.wave_reward
  self.buffs = {}
  for _ = 1, B.items_per_clear do Items.grant(self) end
  local h = self.hero
  h.hp = math.min(h.maxhp, h.hp + math.floor(h.maxhp * B.heal_between_waves))
  for _, u in ipairs(self.units) do
    u.hp = math.min(u.maxhp, u.hp + math.floor(u.maxhp * B.heal_between_waves))
  end
  self.phase = "prep"
end

-- 실시간 진행. dt 를 고정 간격(tick)으로 잘라 진행 → 같은 입력이면 같은 결과(재현 가능).
function Run:step(dt, input)
  if self.phase ~= "fight" then return end
  local B = self.data.balance
  self.tick_acc = self.tick_acc + dt
  while self.tick_acc >= B.tick and self.phase == "fight" do
    self.tick_acc = self.tick_acc - B.tick
    Field.update(self, B.tick, input)
    if self.sandbox then -- 테스트 맵은 끝나지 않는다: 영웅이 죽으면 되살린다
      require("src.core.sandbox").update(self, B.tick)
      if self.hero.hp <= 0 then
        self.hero.hp = self.hero.maxhp
        self.sandbox.hero_deaths = self.sandbox.hero_deaths + 1
      end
      self.wave_time = 0
    elseif self.hero.hp <= 0 then
      self.phase = "lost"
    elseif Field.cleared(self) then
      self:end_wave()
    elseif self.wave_time >= B.max_wave_time then
      self.phase = "lost" -- 끝나지 않는 전투는 패배 처리(버그 신호)
      self.stats.timeout = true
    end
  end
end

-- 자동 플레이: 돈이 되는 만큼 돌리고 싸운다(영웅은 제자리, 카드는 무작위). 시뮬레이터와 테스트가 쓴다.
function Run:autoplay(max_steps)
  max_steps = max_steps or 1000000
  local steps = 0
  while (self.phase == "prep" or self.phase == "fight" or self.phase == "draft") and steps < max_steps do
    if self.phase == "draft" then
      self:pick(self.rng:int(1, #self.offer)) -- 봇은 무작위로 고른다(카드별 성적 비교용)
    elseif self.phase == "prep" then
      if self.use_items ~= false then Items.bot(self) end
      while self:spin() do end
      self:start_fight()
    else
      if self.use_items ~= false then Items.bot(self) end
      self:step(self.data.balance.tick)
    end
    steps = steps + 1
  end
  return self.phase
end

return Run
