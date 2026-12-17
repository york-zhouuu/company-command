# Company Command · 连队指挥

玩家扮演连长，向下属委派任务，根据实际送达的报告调整安排。当前可运行的「西站接应」用一场 20 秒的单人演练检验时间、世界变化与指挥视角之间的关系。

## 运行

用 Godot 4.7.2 导入 [game/project.godot](game/project.godot)，按 F5 开始。macOS 也可以从仓库根目录运行 `./game/启动演练.command`。游戏工程独立运行，无需另行克隆引擎源码、参考游戏或下载模型。

第一局让一班自行接应，第二局在第 5 秒左右关闭防护门。比较两局的收件记录，再拖动局后时间轴，看看一班抵达和连长收到回报之间发生了什么。

[试玩与验证方法](game/README.md) · [独立游戏前提](HudaMarkdown.md)

## 规格与验收

- [X1 模拟时钟](openspec/specs/simulation-clock/spec.md)管理暂停、恢复和有效时间。
- [E2 世界与实体状态](openspec/specs/world-entity-state/spec.md)管理实体身份、局部变化和作用来源。
- [归档提案](openspec/changes/archive/2026-12-18-define-simulation-clock-and-world-state/proposal.md)与[验收记录](openspec/changes/archive/2026-12-18-define-simulation-clock-and-world-state/验收记录.md)说明替换实验、操作截图和待联调范围。

当前采用简化的二维运动与接触规则。估时使用异步计时样例，尚未接入真实决策模型。
