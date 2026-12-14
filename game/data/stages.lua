-- 웨이브 구성: groups = { {id=적id, count=마리수}, ... }  — 적은 오른쪽 끝에서 하나씩 나온다
return {
  { groups = { { id = "slime", count = 4 } } },
  { groups = { { id = "slime", count = 4 }, { id = "bat", count = 3 } } },
  { groups = { { id = "bat", count = 8 } } },
  { groups = { { id = "slime", count = 6 }, { id = "golem", count = 1 } } },
  { groups = { { id = "slime", count = 4 }, { id = "bat", count = 6 }, { id = "golem", count = 2 } } },
}
