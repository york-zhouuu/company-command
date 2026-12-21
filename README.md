# Company Command · 连队指挥

玩家扮演连长，向下属委派任务，根据实际送达的报告调整安排。

[项目交接指南](项目交接.md) · [设计决策](战略模拟引擎-六个核心问题与设计决策.md) · [42 个模块与七期计划](模块概要设计/模块概要设计.md#开发分期) · [八项专项审查](专项审查/连队指挥-专项审查索引.md)

## 开发进度

**正式主场景尚未接入。** 目前可以查阅已实现的模拟系统、模块规格和独立研究记录。[模块进度](模块概要设计/模块概要设计.md#模块进度依据)与[玩法接入](模块概要设计/模块概要设计.md#玩法接入进度)分别说明各模块做到了哪里，以及哪些功能已经连在一起。

[独立游戏](game/README.md)已在对局入口装配 X1 模拟时钟与重写的 E2 世界与实体状态。E2 与 [E1 统一调度](openspec/specs/simulation-event-scheduling/spec.md)已归档。[E2 正式版规格](openspec/specs/world-entity-state/spec.md)和[下游接入记录](openspec/specs/world-entity-state/接入记录.md)记录当前范围。按[正式版本开发原则](HudaMarkdown.md#正式版本开发原则)逐个交付。先读 [AGENTS.md](AGENTS.md)，未经用户主动要求不做测试。

[E1 装配与调度协议](game/runtime/README.md) · [E2 世界事实协议](game/world/README.md) · [按模块反查交接](模块概要设计/跨模块交接.md)

[G3 空间查询](openspec/specs/spatial-queries/spec.md) · [E4 通行与寻路](openspec/specs/traversal-and-pathfinding/spec.md) · [E2 4.5 事发依据与本人反馈](openspec/specs/world-entity-state/接入记录.md#45-事发依据与本人反馈)

[B2 个人感知](openspec/specs/personal-perception/spec.md)已归档并接入对局。按[领取和存取约定](game/perception/README.md)与[下游接入表](openspec/specs/personal-perception/接入记录.md#下游接入表)区分本人察觉、后续记忆和心理影响。

[B1 沟通与送达](openspec/specs/battle-message-delivery/spec.md)已归档。[B3 个人记忆](openspec/specs/personal-memory/接入记录.md)已归档。[双方接口](openspec/specs/battle-message-delivery/设计交接表.md#b1-与-b3-的交接) · [主动管理与持续工作](openspec/specs/personal-memory/设计交接表.md#主动管理与持续工作端口)。

[H1 建筑生成](openspec/specs/building-generation/接入记录.md)、[H2 建筑破坏](openspec/specs/building-destruction/接入记录.md)、[H4 人员伤亡与救援](openspec/specs/personnel-casualties-and-rescue/接入记录.md)和 [E5 装备与维护](openspec/specs/equipment-and-maintenance/接入记录.md)已归档。[B4 玩家知情范围](模块概要设计/跨模块交接.md#玩家知情范围)尚待实施，角色自主决策和任务委派仍待接入。

[X1 规格](openspec/specs/simulation-clock/spec.md) · [模块职责和写入权](模块概要设计/模块概要设计.md) · [七期计划](模块概要设计/模块依赖图.html#plan) · [分层架构](游戏架构图谱.html#progress)

## 设计审查与独立研究

- [专项审查索引](专项审查/连队指挥-专项审查索引.md)按开发问题组织八项审查，覆盖角色自主性、涌现、认知边界、算力预算、游戏性、玩家负担、人物体验和研究方向。
- [架构与 DRY 复审建议](连队指挥-架构与DRY复审建议.md)与 [42 个模块过度设计审查](连队指挥-42个模块过度设计审查.md)记录架构取舍和实现成本。审查意见供开发时参考，当前规则和进度以[项目交接指南](项目交接.md)为准。
- [战斗员快速判断](experiments/bridge-s1/README.md)和[本地并发调度](experiments/zero-hour-dispatch/README.md)是独立实验记录，尚未接入正式游戏。
