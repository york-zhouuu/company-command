# Company Command · 连队指挥

玩家扮演连长，向下属委派任务，根据实际送达的报告调整安排。

[项目交接指南](项目交接.md) · [设计决策](战略模拟引擎-六个核心问题与设计决策.md) · [43 个模块与七期计划](模块概要设计/模块概要设计.md#开发分期) · [八项专项审查](专项审查/连队指挥-专项审查索引.md)

## 开发进度

**正式主场景尚未接入。** 目前可以查阅已实现的模拟系统、模块规格和独立研究记录。[模块进度](模块概要设计/模块概要设计.md#模块进度依据)与[玩法接入](模块概要设计/模块概要设计.md#玩法接入进度)分别说明各模块做到了哪里，以及哪些功能已经连在一起。

[独立游戏](game/README.md)已归档 [X4 对局运行与调度](openspec/specs/battle-runtime/spec.md)。[接入记录](openspec/specs/battle-runtime/接入记录.md)列出八项共用能力、22 个现有模块入口和后续责任。E1 管关卡与环境，X1 管有效时间，E2 确认世界事实，X2 组织同点存取。先读 [AGENTS.md](AGENTS.md) 和[正式版本开发原则](HudaMarkdown.md#正式版本开发原则)，未经用户主动要求不做测试。

[X4 装配与调度协议](game/runtime/README.md) · [E2 世界事实协议](game/world/README.md) · [按模块反查交接](模块概要设计/跨模块交接.md)

[G3 空间查询](openspec/specs/spatial-queries/spec.md) · [E4 通行与寻路](openspec/specs/traversal-and-pathfinding/spec.md) · [E2 4.5 事发依据与本人反馈](openspec/specs/world-entity-state/接入记录.md#45-事发依据与本人反馈)

[B2 个人感知](openspec/specs/personal-perception/spec.md)已归档并接入对局。按[领取和存取约定](game/perception/README.md)与[下游接入表](openspec/specs/personal-perception/接入记录.md#下游接入表)区分本人察觉、后续记忆和心理影响。

[B1 沟通与送达](openspec/specs/battle-message-delivery/spec.md)已归档。[B3 个人记忆](openspec/specs/personal-memory/接入记录.md)已归档。[双方接口](openspec/specs/battle-message-delivery/设计交接表.md#b1-与-b3-的交接) · [主动管理与持续工作](openspec/specs/personal-memory/设计交接表.md#主动管理与持续工作端口)。

[H1 建筑生成](openspec/specs/building-generation/接入记录.md)、[H2 建筑破坏](openspec/specs/building-destruction/接入记录.md)、[H4 人员伤亡与救援](openspec/specs/personnel-casualties-and-rescue/接入记录.md)和 [E5 装备与维护](openspec/specs/equipment-and-maintenance/接入记录.md)已归档。[B4 玩家知情范围](openspec/changes/define-player-visibility/design.md)、[H3 载具损伤](openspec/changes/archive/2026-12-24-define-vehicle-damage/design.md)和[五项业务修复](模块概要设计/跨模块交接.md#修复与规则调整)已有实现，各自保留独立归档。完整角色决策、玩家交互与模型调度仍待接入。

[X1 规格](openspec/specs/simulation-clock/spec.md) · [模块职责和写入权](模块概要设计/模块概要设计.md) · [七期计划](模块概要设计/模块依赖图.html#plan) · [分层架构](游戏架构图谱.html#progress)

## 设计审查与独立研究

[B4 后复审与八项公共能力](专项审查/B4后复审/README.md)记录 X4 抽出前的设计依据，当前职责见[接入记录](openspec/specs/battle-runtime/接入记录.md)。

- [专项审查索引](专项审查/连队指挥-专项审查索引.md)按开发问题组织八项审查，覆盖角色自主性、涌现、认知边界、算力预算、游戏性、玩家负担、人物体验和研究方向。
- [架构与 DRY 复审建议](连队指挥-架构与DRY复审建议.md)与 [42 个模块过度设计审查](连队指挥-42个模块过度设计审查.md)记录架构取舍和实现成本。审查意见供开发时参考，当前规则和进度以[项目交接指南](项目交接.md)为准。
- [战斗员快速判断](experiments/bridge-s1/README.md)和[本地并发调度](experiments/zero-hour-dispatch/README.md)是独立实验记录，尚未接入正式游戏。
