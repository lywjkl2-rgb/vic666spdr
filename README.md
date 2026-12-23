# 문명 6 스피드런 추천 모드

가장 빨리 이기는 수를 게임 화면에서 추천하고, 원하면 대신 두는 모드입니다.
Tuner(FireTuner)를 쓰지 않도록 만들었습니다.

**현재 단계:** 모드만으로 추천과 자동 조작이 되는지 확인하는 v0입니다.
판단 규칙은 아주 단순하고 전쟁, 일꾼, 총독 배치와 진급, 도시국가 사절은 아직 다루지 않습니다.
v1에서 추천 표시, 도시 건설, 연구, 턴 종료가 실제 게임에서 동작하는 것을 확인했습니다.

## 설치 (Windows)

1. `mod/SpeedrunBot` 폴더를 통째로 다음 위치에 복사합니다.
   `문서\My Games\Sid Meier's Civilization VI\Mods\SpeedrunBot`
2. 게임 메인 메뉴 → 추가 콘텐츠 → 모드에서 **Speedrun Bot**을 켭니다.
3. 새 게임을 시작하면 화면 위쪽에 `BOT: OFF` 버튼이 나옵니다.

## 사용

| 조작 | 동작 |
|---|---|
| 왼쪽 클릭 | 추천(`ADVISE`) ↔ 자동(`AUTO`) 전환 |
| 오른쪽 클릭 | 끄기(`OFF`) |

버튼 아래 줄은 실제로 동작이 확인된 기능을 `=OK`로 보여줍니다.
`직접 처리 필요: ...`가 나오면 봇이 아직 처리하지 못하는 결정이니 직접 고르면 이어서 진행합니다.

## 기록 확인

```
python tools/report.py
```

## 개발

```
python -m venv .venv && .venv/bin/pip install lupa pytest
.venv/bin/python -m pytest
```

테스트는 `tests/fake_civ.lua`의 가짜 게임 API로 돌립니다. 실제 게임과 같다는 보장은 없습니다.
