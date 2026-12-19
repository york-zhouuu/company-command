# Company Command · 连队指挥

玩家扮演连长，向下属委派任务，根据实际送达的报告调整安排。默认场景是 30 秒的[双桥阻击战](game/战斗验收/README.md)。两班守桥，一支预备队。随着敌军推进、人员负伤和阵亡，增援时机会改变防线结果。

**首次接手**　[项目交接指南](项目交接.md) · [设计决策](战略模拟引擎-六个核心问题与设计决策.md) · [41 个模块与七期计划](模块概要设计/模块概要设计.md#开发分期) · [第三期提案](openspec/changes/archive/2026-12-19-define-battle-communication-and-player-knowledge/proposal.md)

## 开发进度

**[正式版本开发原则](HudaMarkdown.md#正式版本开发原则)**　七期只安排先后，每个模块按完整职责开发。双桥阻击战用于验收，演练能运行不能替代正式交付。

**第四至六期的 10 个主线模块均已接通，均未完整交付。** [看一场失守、14 局对照和逐项缺口](game/战斗验收/联合复核/README.md)。部署页按 J，开战后按 3 委派。看[合验操作、逐局记录与提交索引](game/战斗验收/第四至六期合验.md)。真实模型仍未接入。

**第三期 B1 沟通与送达、B4 玩家知情范围已完成双桥验收并归档。** [第三期战斗记录与截图](game/战斗验收/v3/README.md)

**第二期与第一、二期重构已归档**　[八组双桥验收](openspec/changes/archive/2026-12-19-refactor-battle-decision-boundaries/验收记录.md) · [设计分工](openspec/changes/archive/2026-12-19-refactor-battle-decision-boundaries/design.md) · [提案与验收规范](游戏架构图谱-模块与规格对照.md#提案规范)。

第一期 **X1 模拟时钟、E2 世界与实体状态** 已验收并归档。第二期 **B2 个人感知、B3 个人记忆** 已完成[西站观察分工验收](openspec/changes/archive/2026-12-19-define-personal-perception-and-memory/验收记录.md)。

**41 个模块中，整模块完成 1 项，未完成 40 项。** 绿色为 X1 模拟时钟。未完成的包括蓝色主干已接通 15 项、黄色部分实现 18 项和灰色待开发 7 项。各期归档记录只覆盖当时验收范围。打开本地[分层进度图](游戏架构图谱.html#progress)，点各模块可对照已实现范围、待补项和依据。[七期计划](模块概要设计/模块依赖图.html#plan)支持按状态筛选。

[![41 个模块的依赖和开发进度，共七期，已完成 1 项、主干已接通 15 项、部分实现 18 项、待开发 7 项](连队指挥-模块开发进度.svg)](模块概要设计/模块概要设计.md#开发分期)

在 GitHub 上可直接读[模块职责与写入权](模块概要设计/模块概要设计.md)和[规格模板](游戏架构图谱-模块与规格对照.md#模块规格模板)。要点选模块查看上下游，请克隆仓库或解压整个项目，在浏览器打开[游戏架构图谱.html](游戏架构图谱.html)或[模块依赖图.html](模块概要设计/模块依赖图.html)。保留两个文件的相对位置即可离线使用。

## 运行

用 Godot 4.7.2 导入 [game/project.godot](game/project.godot)，按 F5 开始。macOS 也可以从仓库根目录运行 `./game/启动演练.command`。游戏工程独立运行，无需另行克隆引擎源码、参考游戏或下载模型。

保留北桥警戒、预案 A 与常规接令，把「通信」切到「首令受阻」。两局都在第 5 秒按 1 增援北桥。第一局等待，第二局在第 6 秒选陈越，按 T 请贺宁转达。战后打开「传递记录」拖到第 8.6 秒，看看陈越何时动身，连长又在何时知道。

[![双桥阻击战 · 第 8.6 秒的逐人传递与回执](game/战斗验收/v3/paths.png)](game/战斗验收/v3/README.md)

[试玩与验证方法](game/README.md) · [独立游戏前提](HudaMarkdown.md)

## 规格与验收

- [X1 模拟时钟](openspec/specs/simulation-clock/spec.md)管理暂停、恢复和有效时间。
- [E2 世界与实体状态](openspec/specs/world-entity-state/spec.md)管理实体身份、局部变化和作用来源。
- [B2 个人感知](openspec/specs/individual-perception/spec.md)和[B3 个人记忆](openspec/specs/individual-memory/spec.md)明确每名角色当时能察觉什么、能回忆和复核什么。
- [战斗决策交接](openspec/specs/battle-decision-handoff/spec.md)规定个人选择、接令、执行、送达与复盘的边界，见[重构验收](openspec/changes/archive/2026-12-19-refactor-battle-decision-boundaries/验收记录.md)。
- [第一期归档提案](openspec/changes/archive/2026-12-18-define-simulation-clock-and-world-state/proposal.md)与[验收记录](openspec/changes/archive/2026-12-18-define-simulation-clock-and-world-state/验收记录.md)说明替换实验、操作截图和待联调范围。

后续测试项目必须在实际交战中复现双方阵亡并解释战果。西站仅供历史回归。当前双桥使用简化的二维交火与本地规则，尚未接入真实决策模型。
