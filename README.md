# Company Command · 连队指挥

玩家扮演连长，向下属委派任务，根据实际送达的报告调整安排。当前可运行的「西站接应」用一场 20 秒的单人演练检验时间、世界变化与指挥视角之间的关系。

**首次接手**　[项目交接指南](项目交接.md) · [设计决策](战略模拟引擎-六个核心问题与设计决策.md) · [41 个模块与七期计划](模块概要设计/模块概要设计.md#开发分期) · [第二期提案](openspec/changes/define-personal-perception-and-memory/proposal.md)

## 开发进度

第一期 **X1 模拟时钟、E2 世界与实体状态** 已验收并归档。第二期 **B2 个人感知、B3 个人记忆** 已完成提案评审，尚未实施。下图中绿色表示已验收，黄色表示有局部样例，灰色表示待开发。蓝框标出第二期主线与配套能力。

[![41 个模块的依赖和开发进度，共七期，已完成 2 项、有样例 19 项、待开发 20 项](连队指挥-模块开发进度.svg)](模块概要设计/模块概要设计.md#开发分期)

在 GitHub 上可直接读[模块职责与写入权](模块概要设计/模块概要设计.md)和[规格模板](游戏架构图谱-模块与规格对照.md#模块规格模板)。要点选模块查看上下游，请克隆仓库或解压整个项目，在浏览器打开[游戏架构图谱.html](游戏架构图谱.html)或[模块依赖图.html](模块概要设计/模块依赖图.html)。保留两个文件的相对位置即可离线使用。

## 运行

用 Godot 4.7.2 导入 [game/project.godot](game/project.godot)，按 F5 开始。macOS 也可以从仓库根目录运行 `./game/启动演练.command`。游戏工程独立运行，无需另行克隆引擎源码、参考游戏或下载模型。

第一局让一班自行接应，第二局在第 5 秒左右关闭防护门。比较两局的收件记录，再拖动局后时间轴，看看一班抵达和连长收到回报之间发生了什么。

[试玩与验证方法](game/README.md) · [独立游戏前提](HudaMarkdown.md)

## 规格与验收

- [X1 模拟时钟](openspec/specs/simulation-clock/spec.md)管理暂停、恢复和有效时间。
- [E2 世界与实体状态](openspec/specs/world-entity-state/spec.md)管理实体身份、局部变化和作用来源。
- [归档提案](openspec/changes/archive/2026-12-18-define-simulation-clock-and-world-state/proposal.md)与[验收记录](openspec/changes/archive/2026-12-18-define-simulation-clock-and-world-state/验收记录.md)说明替换实验、操作截图和待联调范围。

当前采用简化的二维运动与接触规则。估时使用异步计时样例，尚未接入真实决策模型。
