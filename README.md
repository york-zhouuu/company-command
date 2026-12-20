# Company Command · 连队指挥

玩家扮演连长，向下属委派任务，根据实际送达的报告调整安排。

[项目交接指南](项目交接.md) · [设计决策](战略模拟引擎-六个核心问题与设计决策.md) · [41 个模块与七期计划](模块概要设计/模块概要设计.md#开发分期)

## 开发进度

[独立游戏](game/README.md)已在对局入口装配 X1 模拟时钟与重写的 E2 世界与实体状态。正式关卡和多项消费方还未接入，暂无可运行的主场景。E2 与 [E1 统一调度](openspec/specs/simulation-event-scheduling/spec.md)已归档。[E2 正式版规格](openspec/specs/world-entity-state/spec.md)和[下游接入记录](openspec/specs/world-entity-state/接入记录.md)记录当前范围。按[正式版本开发原则](HudaMarkdown.md#正式版本开发原则)逐个交付。先读 [AGENTS.md](AGENTS.md)，未经用户主动要求不做测试。

[E1 装配与调度协议](game/runtime/README.md) · [E2 世界事实协议](game/world/README.md) · [按模块反查交接](模块概要设计/跨模块交接.md)

[G3 空间查询](openspec/specs/spatial-queries/spec.md) · [E4 通行与寻路](openspec/specs/traversal-and-pathfinding/spec.md) · [E2 4.5 事发依据与本人反馈](openspec/specs/world-entity-state/接入记录.md#45-事发依据与本人反馈)

[B2 个人感知](openspec/specs/personal-perception/spec.md)已归档并接入对局。按[领取和存取约定](game/perception/README.md)与[下游接入表](openspec/specs/personal-perception/接入记录.md#下游接入表)区分本人察觉、后续记忆和心理影响。

[B1 沟通与送达](openspec/changes/define-battle-communication/proposal.md)与 [B3 个人记忆](openspec/changes/define-personal-memory/proposal.md)均待评审。先完整交付 B1，再由 B3 采用。[双方接口](openspec/changes/define-battle-communication/设计交接表.md#b1-与-b3-的交接) · [主动管理与持续工作](openspec/changes/define-personal-memory/设计交接表.md#主动管理与持续工作端口)。

[X1 规格](openspec/specs/simulation-clock/spec.md) · [模块职责和写入权](模块概要设计/模块概要设计.md) · [七期计划](模块概要设计/模块依赖图.html#plan) · [分层架构](游戏架构图谱.html#progress)
