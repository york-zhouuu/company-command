# 重写、保留与退出清单

这是拟议迁移路线。路径和行号指向提案编写时的工作区。原有改动、档案与复盘均保持原样。应用时先保存可恢复版本，包含尚未进入版本库的有效源码与数据，确认能恢复后再替换。

## 哪些旧约定继续有效

| 原变更 | 保留 | 由本变更重新验收 |
|---|---|---|
| [项目方向](../define-company-command-game/proposal.md) | 连长交付责任，正常回传友军可见，人物可跨场延续 | 个人已知如何进入行动、玩家视图和复盘 |
| [个人履历](../build-personnel-dossiers/proposal.md) | 正式资格、实践证据、文字评价、组织与服役记录 | 能力在现场如何被知道、被采用、被纠正，所有出勤如何一次结算 |
| [战斗人员 Agent](../build-battle-personnel-agents/proposal.md) | 个人与岗位分离、可追查摘要与按需查阅 | 学会的经验和私人经历能否影响下一次判断 |
| [战场接入](../build-frontline-battlefield-integration/proposal.md) | 主机权威、按值保存、命令版本与职责交接 | 退出受管与原版逐实体分流，重做统一观察、行动与显示 |
| [连排班 Agent](../build-company-command-agent-framework/proposal.md) | 持续履责、技能、预期、触发、复查和真人试玩 | 移除关卡代决策，双方都用正式入口。旧 7.7 真人项保持原状态 |

现有变更均尚在 changes 目录。归档时保留历史与适用范围，先核对语义重叠，再同步主规范，避免把旧的双运行时、固定场景与本次正式对局并列为同一产品要求。当前变更不改旧勾选、不代填真人结果。

## 能复核的断点

| 现状及源码 | 影响 | 新版必须从对局证明什么 |
|---|---|---|
| [成员观察与 contact](../../../Frontline/scripts/game/behavior/agent_runtime.gd#L192)写入旧 inbox，[指挥模式提前返回](../../../Frontline/scripts/game/behavior/agent_runtime.gd#L632)，[另一套入口](../../../Frontline/scripts/game/command/field_command.gd#L849)只处理自己的 mail | 本人有反应，岗位未必能用到经历 | 同一人的反应、记忆和判断能连到同一原始观察，转报后接收人也能追到来源 |
| [can_respond](../../../Frontline/scripts/game/command/field_command.gd#L950)检查 roles，[能力识别函数](../../../Frontline/scripts/game/characters/capabilities.gd#L28)只找到[单独检查](../../../Frontline/tests/unit/company.gd#L50) | 无分工者的部分更新缺失，能力差异未证实 | 无令、无模型、只任职、收到越级命令四种状态均有连续体验，实际判断能引用相关经历 |
| [车站分配](../../../Frontline/scripts/game/command/station.gd#L139)直接按实体位置排序，[登记员候选](../../../Frontline/scripts/game/command/field_command.gd#L330)按主机当前可用性筛选 | 不可知变化可能改变选项 | 固定本人已知，改变未送达状态，只允许真实可执行性与本人随后能获得的结果变化 |
| [分派](../../../Frontline/scripts/game/command/field_command.gd#L201)调用关卡目的，[钟楼](../../../Frontline/scripts/game/command/clock_battle.gd#L51)写死班号职责和对手时间表 | 角色可做的选择太少，换边与换图缺少可解释性 | 两方首版计划都有责任人和来源，地图数据无行动编排，换班号无需改关卡 |
| [成员选核实](../../../Frontline/scripts/game/command/field_command.gd#L482)改变原话发送延迟，[部分情境](../../../Frontline/scripts/game/command/field_command.gd#L772)提前写好问题 | 延迟报告看起来像重新核实 | 每次核实都有实际请求、时间消耗、证据或无结果 |
| [班组状态生成](../../../Frontline/scripts/game/command/clock_battle.gd#L154)直接统计并[发给玩家](../../../Frontline/scripts/game/command/field_command.gd#L169)，[岗位更新](../../../Frontline/scripts/game/command/field_command.gd#L554)早于部分版本校验 | 玩家收到细节，负责人缺少依据，旧件可能进入当前视图 | 常规回报送到实际责任人，公开计分另列，失效件只留历史 |
| [请求去重](../../../Frontline/scripts/game/command/field_queue.gd#L40)与[钟楼提交](../../../Frontline/scripts/game/command/clock_battle.gd#L96)未核对关键消息的新旧 | 任务未改版时旧依据仍能生效 | 同一意图前提已变时旧提议停止，保留原选择也必须留下新依据 |
| [小地图](../../../Frontline/scripts/ui/hud_minimap.gd#L709)按可见实体当前位置画点，[指挥界面](../../../Frontline/scripts/ui/clock_board.gd#L79)直接持有关卡状态 | 正常公开计分与受限详情容易混用 | 在本地、远端、重连、缩放和当时视角中，停更后的友军标记只按有来源的材料变化 |

这些问题覆盖不同模式，不能据此推断所有旧路径同时发生了相同错误。旧比较数据见[结果说明](../../../Frontline/docs/FIELD-RESULTS.md)及[逐局数据](../../../Frontline/docs/verification/clock/comparison.json)。

## 动哪些模块

以下相对路径以 [Frontline](../../../Frontline/) 为根。`game/`、`autoload/`、`ui/` 均位于 `scripts/`。重写到能独立承担职责为止，不将旧类包在一层新名称里继续持有第二份状态。

| 旧入口或资产 | 处理方式 | 迁移完成的标志 |
|---|---|---|
| `scripts/main.gd`、`scripts/ui/menu.gd`、`game/map/company_drill.gd` | 重写装配，正式菜单加载对局数据和控制方，去掉模式决定人物是否受管的开关 | 同一局配置能由可见菜单和无界面记录器打开，主机或客户端不再静默改成另一种玩法 |
| `game/core/world.gd`、`rules.gd` | 保留世界时钟和底层实体服务，重写生成、离场、指令路由、每步顺序与关闭过程 | 只有一个运行时推进角色，两方均使用相同的装配方式，双方都能独立判断 |
| `game/soldiers/soldier.gd`、`squad.gd`、`soldier_brain.gd`、`squad_brain.gd`、`game/ai/commander_ai.gd`、`delegation.gd` | 保留独立的身体推进和表现，分离基础动作，移除旧自动决策、直接改职责和重复转报 | 人物、成员组和指挥员都不能通过旧回调改写当前计划。传统 AI 仅以独立对照策略出现 |
| 载具、建筑、室内、交互任务、动画与导航回调 | 保留通用世界规则，重写所有可修改人物任务、归属、占用或上报结果的交叉入口 | 设施与移动结果通过行动编号返回，不隐式重派、接管或宣布整项任务完成 |
| `scripts/personnel/`、`game/characters/`、`scripts/personnel_agents/` | 保留履历与出勤事实，复查标识和存储接口。合并多份能力、记忆、查阅和调度实现，去掉关卡专用资格和固定出勤日期 | 新任务不依赖特定登记岗位、样例姓名或名单索引。档案读取可按任期撤回 |
| `game/behavior/agent_runtime.gd`、`game/knowledge/inbox.gd`、`game/command/field_mind.gd` | 重写为个人观察、统一投递、个人认知、岗位资料四个职责。保留值副本、历史去重和任期语义 | 空闲者、班长与成员不会因场景不同而改走另一条管道 |
| `game/command/field_command.gd`、`assignment.gd`、`field_queue.gd`、`game/behavior/action_executor.gd`、`rule_policy.gd` | 分拆为组织责任、决策调度与行动裁决，删除重复任务表和默认取首项的伪判断 | 任一有效改动都能定位唯一提交者、依据和受影响资源 |
| `game/command/clock_battle.gd`、`station.gd`、`field_mission.gd`、`game/map/mapgen.gd` 的演练分支 | 地图只留下布局与目标数据，共用计分判定。原有队员调度、剧情选项、按秒改令和自动纠偏退出正式路径 | 新对局无关卡专属人物策略，旁观和换边不需要重写逻辑 |
| `tools/field_worker.py`、`tools/play_command.py`、旧 trials 和 comparison 工具 | 只保留必要的后端适配、启动和只读分析。移出直接生成行为的实验驱动 | 正式对局从菜单运行，关闭实验工具后决策仍正常。旧样本仅作诊断 |
| `game/player/player_input.gd`、`game/bots/`、`autoload/orders_sync.gd`、`game/core/replication.gd` 与 HUD | 重写命令入口、按人投影及网络分发，消除 UI 直读裁判和岗位字典 | 玩家、Bot、主机、客户端与重连使用同权限数据，越权请求不改世界 |
| `game/core/battle_stats.gd`、`battle_orders.gd`、`battle_recording.gd`、`order_feed.gd`、`state_dump.gd`、`game/behavior/decision_journal.gd` | 合并为分版记录、离线重演、全员贡献与结算接口，旧格式只读 | 重放无需后端，不能重复结算。原始历史、个人视角和事后全局可分别核对 |

## 实施时如何查验交叉改动

下表中的编号对应[实施任务](tasks.md)。一项功能同时涉及多处时，验收沿同一人物、任务与证据追到底。局部函数返回正确不足以宣布角色具备该能力。

| 能力 | 主要任务 | 必须接到的另一端 |
|---|---|---|
| [连续人物](specs/character-lifecycle/spec.md) | 3.1、3.2、3.6 | 7.4 接任和 8.6 再次出勤 |
| [日常感知](specs/personal-perception/spec.md) | 3.3 至 3.5 | 4.2 角色判断与 5.2 动作反馈 |
| [认知记忆](specs/belief-and-memory/spec.md) | 4.1、4.4 至 4.6 | 6.2 实际读取和 8.5 当时视角 |
| [通信](specs/evidence-delivery/spec.md) | 4.2 至 4.4 | 7.3 责任人收到，8.1 玩家只见已知 |
| [行动裁决](specs/action-arbitration/spec.md) | 5.1 至 5.5 | 6.4 迟到决定和 7.5 控制权切换 |
| [自主决策](specs/autonomous-deliberation/spec.md) | 6.1 至 6.5 | 10.2 至 10.4 实际推理，11.3 判断贡献 |
| [授权与履责](specs/delegated-responsibility/spec.md) | 7.1 至 7.5 | 8.2 必要请示与 11.6 真人体验 |
| [连长视角](specs/commander-perspective/spec.md) | 8.1 至 8.5 | 12.2 重连与离线复盘 |
| [实局对抗](specs/open-match-play/spec.md) | 9.1 至 9.5 | 11.1 至 11.4 第一处行为分歧 |
| [整局切换](specs/gameplay-cutover/spec.md) | 第 1、2、12 组 | 8.4 恢复、11.5 负载与旧版回退 |

## 何时删旧实现

1. **保留恢复点。** 记录当前工作区版本、实际加载入口、修改中与未跟踪的依赖、档案副本、旧录像样本和读法。旧版可在独立副本中读取，原始用户数据不迁就新格式做覆盖转换。
2. **新局独立接管。** 在创建世界时只装入新一套系统。先让无命令个人从出勤走到反馈，再接上同伴、职务、对局。未覆盖的能力明确报告缺失，禁止暗中调用被替换的旧决策模块。
3. **逐组拆除。** 每组都检查场景资源、自动加载、信号、计时器、重连、菜单、Bot 与旧工具对它的引用。沿一条真实职责记录追到实际写入者。只观察到旧调用次数为零不足以证明已删除入口。
4. **切换与回退。** 新局完成人物、权限、双边、回放、存档、网络和负载验证后切换默认入口。旧写入者及临时开关从生产代码删除，必要旧版读取器隔离。发生重复写入、隐情泄漏、档案损坏或无法重演时停止切换，退出当前局后用版本配套副本恢复，保留失败记录。
5. **区分证据。** 工程切换记录只能证明运行路径与数据一致。模型贡献、对局差异和玩家信任仍按[实局说明](playbook.md)分别报告，不能因代码已删除而视为通过。
