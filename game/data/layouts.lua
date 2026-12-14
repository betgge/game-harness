-- 게임 화면 배치(같은 게임 규칙, 보여 주는 방식만 다름). 통제 UI 게임 탭에서 골라 띄운다.
-- 새 배치를 넣으면 tools/dev.py 의 VARIANTS 에도 한 줄(이름·설명) 추가.
-- scale: 필드를 몇 배로 그릴지(정수만 — 픽셀 한 칸 크기 통일 유지) / camera: 영웅을 따라가는 카메라
-- floor: grass(풀밭) / stone(돌바닥)
return {
  field = {
    slot = { x = 10, y = 40, cell = 42 },
    view = { x = 148, y = 32, w = 484, h = 292 },
    scale = 1, camera = false, floor = "grass",
  },
  zoom = {
    slot = { x = 13, y = 33, cell = 38, overlay = true },
    view = { x = 0, y = 26, w = 640, h = 306 },
    scale = 2, camera = true, floor = "grass",
  },
  dungeon = {
    slot = { x = 504, y = 40, cell = 42 },
    view = { x = 8, y = 32, w = 484, h = 292 },
    scale = 1, camera = false, floor = "stone", vignette = true,
  },
}
