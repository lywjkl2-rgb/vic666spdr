# 전투 시뮬레이터

실제 모드(`mod/SpeedrunBot/SpeedrunBot.lua`)를 고치지 않고 그대로 읽어, 작은 지도에서 상대 수도를 두고 전쟁을 반복합니다.

- `world.lua`: 육각 지도, 문명 6 피해 공식, 이동·지배 구역·궁수 시야·회복·성벽·홍수·진급·생산, 그리고 상대의 행동
- `battle.py`: 여러 판을 한꺼번에 돌려 승률을 재고 설정값을 찾는 도구
- `colab.ipynb`: [Colab에서 열기](https://colab.research.google.com/github/lywjkl2-rgb/vic666spdr/blob/claude/nice-ritchie-ujxt87/sim/colab.ipynb)

```
pip install lupa
python sim/battle.py                    # 지금 모드의 승률
python sim/battle.py --rev 1149af7      # 옛 버전과 비교
python sim/battle.py --tune 10 --save tune.json
python sim/battle.py --extra '{"bonus": 4}'   # 상대 전투력 +4 (높은 난이도 흉내)
```

## 실제 게임과 맞춰 본 것

한 번 싸울 때의 평균 피해입니다. 실제 값은 v17 그리스 대 네덜란드 판의 로그입니다.

| | 실제 | 시뮬레이터 |
|---|---|---|
| 우리 근접 공격 (준 피해 / 받은 피해) | 41 / 23 | 37 / 25 |
| 우리 궁수 공격 | 32 | 32 |
| 상대 근접 공격 (준 피해 / 받은 피해) | 34 / 30 | 33 / 29 |
| 상대 궁수 공격 | 30 | 32 |

## 지금까지 찾은 것

v20의 전투 설정값은 `--tune 8`로 찾았습니다. 탐색에 쓰지 않은 전투 1,200판씩에서 승률 34% → 41%(차이 +7.0%p ± 3.1), 잃은 유닛은 한 판에 8.2 → 8.9기입니다.

## 믿으면 안 되는 것

- 상대의 행동은 몇 판의 로그에 맞춘 **추측**입니다. 문명 6의 AI가 아닙니다.
- 도시국가의 참전, 화재, 바다, 정찰, 건설자, 외교, 총독은 없습니다.
- 승률은 버전끼리 비교하는 용도입니다. 실제 승률이 아닙니다.
