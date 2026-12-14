-- 슬롯 심볼 = 소환되는 유닛. 수치는 여기서만 바꾼다(코드에 숫자 박지 않기).
-- weight: 슬롯에 나올 가중치 / gold: 유닛 대신 골드를 주는 심볼
-- speed: 이동 속도(픽셀/초) / range: 사거리 / cooldown: 공격 간격(초) / ranged: 화살 그림을 그림
-- 스프라이트: game/assets/sprites/<id>.png 가 있으면 자동으로 그 그림을 쓴다. faces: 그림이 보는 방향(1=오른쪽)
return {
  { id = "sword",  name = "Sword",  glyph = "S", color = { 0.86, 0.32, 0.30 }, faces = 1, weight = 40,
    hp = 30, atk = 6, speed = 55, range = 16, cooldown = 0.7 },
  { id = "bow",    name = "Bow",    glyph = "B", color = { 0.36, 0.76, 0.38 }, faces = 1, weight = 35,
    hp = 18, atk = 5, speed = 45, range = 120, cooldown = 0.9, ranged = true },
  { id = "shield", name = "Shield", glyph = "H", color = { 0.38, 0.52, 0.92 }, faces = 1, weight = 25,
    hp = 70, atk = 2, speed = 40, range = 14, cooldown = 1.0 },
  { id = "coin",   name = "Coin",   glyph = "$", color = { 0.96, 0.80, 0.24 }, weight = 30, gold = 6 },
}
