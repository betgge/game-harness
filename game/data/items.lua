-- 소모 아이템: 라운드(웨이브)를 깰 때마다 무작위로 하나 받아 가방에 넣고, 플레이어가 원할 때 숫자 키 1·2·3 으로 쓴다.
-- 강화 카드(빌드)와 달리 '언제·어디서 쓰나'가 플레이어 실력이 되도록.
-- use: "any"(언제나) / "fight"(전투 중만) / "prep"(준비 단계만)
-- kind: heal_hero / heal_units / bomb / freeze / rally / shield / gold / free_spin
-- icon: src/ui.lua 의 아이콘 이름
return {
  { id = "potion", name = "POTION", desc = "Heal hero 50%", kind = "heal_hero", value = 0.5, use = "any", weight = 10, icon = "potion" },
  { id = "elixir", name = "ELIXIR", desc = "Heal all units 60%", kind = "heal_units", value = 0.6, use = "any", weight = 7, icon = "elixir" },
  -- 폭탄 피해 = base + per_round x 라운드. 영웅 둘레 radius 안의 적 전부
  { id = "bomb", name = "BOMB", desc = "Blast enemies around the hero", kind = "bomb", base = 30, per_round = 6, radius = 64, use = "fight", weight = 9, icon = "bomb" },
  { id = "frost", name = "FROST", desc = "Freeze all enemies 3s", kind = "freeze", duration = 3, use = "fight", weight = 7, icon = "frost" },
  { id = "horn", name = "WAR HORN", desc = "Allies attack 2x faster 6s", kind = "rally", value = 2, duration = 6, use = "fight", weight = 7, icon = "horn" },
  { id = "aegis", name = "AEGIS", desc = "Hero invincible 5s", kind = "shield", duration = 5, use = "fight", weight = 6, icon = "aegis" },
  { id = "pouch", name = "GOLD POUCH", desc = "+12 gold", kind = "gold", value = 12, use = "any", weight = 6, icon = "coin" },
  { id = "reel", name = "LUCKY REEL", desc = "One free spin", kind = "free_spin", use = "prep", weight = 6, icon = "reel" },
}
