-- 강화 카드(무한 모드에서 라운드마다 3장 중 1장 선택). 같은 카드를 여러 번 고를 수 있다(겹쳐 쌓임).
-- kind: atk(공격 +%) / hp(체력 +%) / cd(공격 속도: 0.75 = 33% 빨라짐) / range(사거리 +%) — 모두 덧셈으로 쌓임
--       hero_hp(영웅 최대 체력 +) / hero_atk(영웅 공격 +) / max_units(유닛 칸 +) / spin_cost(슬롯 비용 -) / gold(라운드 보상 +)
-- target: 유닛 id 또는 "all". weight: 나올 가중치(높을수록 자주). max: 최대 몇 번까지 고를 수 있나
return {
  { id = "all_atk",    name = "SHARPEN",     desc = "All units +15% ATK",    kind = "atk",   target = "all",    value = 1.15, weight = 10 },
  { id = "all_hp",     name = "ARMOR",       desc = "All units +20% HP",     kind = "hp",    target = "all",    value = 1.20, weight = 10 },
  { id = "sword_atk",  name = "BLADE DRILL", desc = "Swords +35% ATK",       kind = "atk",   target = "sword",  value = 1.35, weight = 7 },
  { id = "bow_cd",     name = "QUICK DRAW",  desc = "Bows attack 25% faster", kind = "cd",   target = "bow",    value = 0.75, weight = 7, max = 5 },
  { id = "bow_range",  name = "LONGBOW",     desc = "Bows +30% range",       kind = "range", target = "bow",    value = 1.30, weight = 5, max = 3 },
  { id = "shield_hp",  name = "TOWER WALL",  desc = "Shields +50% HP",       kind = "hp",    target = "shield", value = 1.50, weight = 7 },
  { id = "hero_hp",    name = "VITALITY",    desc = "Hero +12 max HP, full heal", kind = "hero_hp", value = 12, weight = 8 },
  { id = "hero_atk",   name = "HERO STRIKE", desc = "Hero +3 ATK",           kind = "hero_atk", value = 3,  weight = 7 },
  { id = "max_units",  name = "BARRACKS",    desc = "+1 unit slot",          kind = "max_units", value = 1, weight = 4, max = 6 },
  { id = "spin_cost",  name = "LOADED REELS", desc = "Spins cost 1 less",    kind = "spin_cost", value = 1, weight = 4, max = 1 },
  { id = "gold",       name = "TREASURY",    desc = "+6 gold every round",   kind = "gold",  value = 6, weight = 6 },
}
