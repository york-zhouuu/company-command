# 从一个活生生的队员，到一支可以托付的连队

## Why

玩家把一排的任务交出去，转去处理二排时，应该能相信每个人仍在观察、判断、履责，也能理解下属何时需要自己拍板。当前同一个人的即时反应和岗位判断可能互不相通，分工程序又能直接读取尚未回传的现场状态，关卡还提前做了不少决定，导致玩家和开发者都难以判断一次行动究竟来自谁、依据是什么。

## What Changes

- **从没有收到任何命令的人开始。** 孙宁停在原地，知道自己刚才尝试了什么、哪些事还没确认，也可以主动询问。担任班长后，他带着自己的经历，接过岗位上待兑现的承诺。交还职务不会抹掉他的个人经历。
- **BREAKING** 重写 Frontline 在本项目中的角色、班组、指挥与关卡决策路径。新对局只有一套角色运行时、一条投递路径和一个行动裁决入口。拆除重复收件箱、旧 AI 代写任务、场景定时派工和面板直读现场的路径。按完整对局切换并最终删除被替代的生产代码。
- **让人物的了解有来处。** 个人观察、身体感受、行动反馈、听取他人报告和自己的推断分开记录。人的注意力有限，记忆会过时，可以主动核实。位置有更新、知道任务进度、收到新命令分别成立。履历和与同伴相处的经历影响判断。
- **把决定和责任一起交出去。** 成员可表达困难，班长能查阅履历、自主分组与重新分工，排长能协调多个班。负责人自己提出预期、登记复查条件、修改计划、验证结果。玩家可查看已知进度、逐级改令或越级点名下令，只有超出授权的取舍需要请示。
- **让模型成为可更换的决策来源。** 留出本地小模型和另一种快速判断能力的接入位置。成员与指挥员共享个人认知，指挥员也能快速处理简单事情。具体后端、名称、模型权重及硬件预算留到提案后选定。
- **BREAKING** 重做玩家地图、任务板、客户端同步与复盘。实时画面遵守玩家当刻的知情范围。事后可以切换到某人的视角，查出哪些依据在当时已经到达，哪些结论后来才得到证实。
- **让玩家直接开一局。** 配置地图、编制、双方目标、公开规则和控制方即可开局。进攻、防守、换边、镜像或换图复玩都由同一套规则驱动。对手也承担实际决策责任。保留无变化、失败、误判和未发生协作的对局，分别判断自主性、模型贡献和连长负担。

## Capabilities

### New Capabilities

- `character-lifecycle` — [人物、身体、履历、任职与同伴关系的连续性](specs/character-lifecycle/spec.md)。
- `personal-perception` — [日常感知、注意力、自身反馈和主动核实](specs/personal-perception/spec.md)。
- `belief-and-memory` — [个人已知、推断、矛盾、遗忘与证据摘要](specs/belief-and-memory/spec.md)。
- `evidence-delivery` — [个人和岗位收发、转报、时效、失联与恢复](specs/evidence-delivery/spec.md)。
- `action-candidates` — [由引擎逐人生成选项，模型在有效集合中选择，执行结果回到本人](specs/action-candidates/spec.md)。
- `autonomous-deliberation` — [轻量判断、完整规划、方法、工具、角色自设预期与复查](specs/autonomous-deliberation/spec.md)。
- `delegated-responsibility` — [连排班授权、并行分工、接替、协调和持续履责](specs/delegated-responsibility/spec.md)。
- `action-arbitration` — [决策提交、行动占用、中断、反馈与任务验收](specs/action-arbitration/spec.md)。
- `commander-perspective` — [玩家已知地图、越级下令与岗位接替、可理解的回报、同步与分视角回放](specs/commander-perspective/spec.md)。
- `open-match-play` — [无预编排对局、对手、换边换图与行为差异归因](specs/open-match-play/spec.md)。
- `gameplay-cutover` — [整局迁移、旧逻辑退出、兼容处理和规模验证](specs/gameplay-cutover/spec.md)。

### Modified Capabilities

无。仓库尚未建立归档主规范。现有五份变更的取舍见[替换清单](migration.md)，旧任务的完成标记不继承到本变更。

## Impact

涉及 Frontline 从开局、角色生成、世界推进、组织命令到显示、存档、回放及出勤结算的整条路径。保留能独立验证的 Godot 世界能力、表现资产和人物档案，重写交叉职责。新旧对局数据显式分版，既有档案和原始记录保留。范围聚焦这款实时战略游戏的局内体验，长期经营、通用 Agent 平台、修改 Godot 内核和此次模型采购安装均不在范围内。

[架构设计](design.md) · [替换清单](migration.md) · [实际对局验收](playbook.md) · [实施任务](tasks.md)
