## Why

北桥交火，连长派贺宁和陈越增援。第三期即便前方已塌，援兵仍沿直线到岗，玩家无法判断沉默是没接令、受阻还是已经在绕行。

## What Changes

- 让角色凭个人所知判断可尝试的办法，到场受阻后才出现本地反馈。用限宽便道检验等待、争用和放弃。
- 拆出行动条件、资源许可、持续执行和真实路段核对。保留原有通信、同时交火和伤亡归因。
- 用同一增援命令，对照桥面完整、交火损坏、绕行与停步。下一期接慢答，第六期接任务授权。

## Capabilities

### New Capabilities

- `action-options` · C4 个人选项与未知条件
- `action-permits` · D2 行动许可与独占资源
- `action-execution` · E3 持续动作与中断
- `passage-evidence` · E4 已知路线与现场通行

### Modified Capabilities

沿用现有主规格，新增职责单列。

## Impact

改动 [双桥](../../../game/bridges/battle.gd)、[角色](../../../game/bridges/roles.gd) 和存档。用 Godot 向量及已有世界提交，不把全图交给导航器。这里只验证局部通路、伤员步速和占用，完整建筑、装备与载具损伤另行接入。旧档留在原槽。
