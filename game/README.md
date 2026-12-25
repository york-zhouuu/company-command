# 连队指挥 · 独立游戏

[任期、命令与任务责任](command/README.md) 收录 C2、D1、D5 的调用入口、本人处理、收权、履历与战间筹备。

[项目原则](../AGENTS.md) · [跨模块交接](../模块概要设计/跨模块交接.md) · [X4 装配与调度](runtime/README.md) · [E2 事实与空间协议](world/README.md) · [实际进度](../openspec/specs/world-entity-state/接入记录.md)

[工程](project.godot)将 [Battle](runtime/battle.gd) 登记为自动加载入口。[主场景](client/main.tscn)进入[系统菜单](client/README.md)，不自动开局。正式发行关卡与战术页面另由内容和业务方提供。

- [X3 本地推理与调度](inference/README.md) 已在产品清单登记。首发可玩对局需要 Apple Silicon 上的受信双模型安装。资源不足或组合不符时拒绝新候选，原局保留。只读历史不启动模型。C1、C3、C4 尚未装配，不产生角色判断。
- [Session](runtime/session.gd) 在候选实例内建局或恢复，所有已启用方就绪后才切换。[X1](core/clock.gd) 交有效时段，[Agenda](runtime/agenda.gd) 组织到期、条件唤醒、连续动作与同刻处理。
- [各模块入口](product.gd) 分别声明操作与依赖，[E2](world/entry.gd) 汇总世界定义和写权。[World](world/world.gd) 发放用途入口，[Publication](world/publication.gd) 发布完整变化。[Chronicle](world/chronicle.gd) 和 [Vault](runtime/vault.gd) 负责历史和共同保存边界。
- [G6 几何资源](resources/README.md)按版本读入部件。[G3 空间查询](spatial/README.md)从 E2 取空间快照与增量，给 E2 提交前复核，并按职责提供观察、重叠、运动接触和净空。
- [E4 通行与寻路](traversal/README.md)分别向 C4、D2、E3 提供个人路线、局部条件与实际可走前段。[D1](action/consent.gd) 核权，[D2](action/reservations.gd) 的局部申请与 [E3](action/occupancy.gd) 的入离座已接入。C4 和角色主动授权的实际来源还未装配。
- [E5 装备与维护](equipment/README.md)管原件、功能、维修、消耗、层响应与设备测量。[B1 沟通与送达](communication/README.md) 管分段传递、回执、实际查阅、撤权与授权回传。B2 交实际察觉。[B3 个人记忆](memory/README.md) 已采用。[B4 玩家知情范围](visibility/README.md)按任期接收个人简报、设备报告及另行授权的玩家共享。角色自主表达、实际界面与播放各归消费方。
- [事发依据](world/README.md#事发依据)、[个人授权](runtime/README.md#个人感知的受限入口)与 [D2/E3 本人待领](action/README.md)已提供。[B2 个人感知](perception/README.md) 已装配，结合感官条件和注意形成个人片段。B3 已独立采用。C5 亲历采用和 D3 实际签收待各方接入。

以上为源码接入情况。新事实、新用途、新动作或版本迁移先读相应接口文档和对应 OpenSpec，更新提供方与消费方的接入记录。
