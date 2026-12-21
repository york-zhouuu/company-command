# E1 装配、时间与存取协议 · 第 2 版

[E5 正式部署、作业和存取](../equipment/README.md)采用 E5 声明 3。E1 安装 E2.portions、E3.equipment，借共同结清截面让 [X2](vault.gd)按分支一次提交地点、人物和装备。[U9](../../openspec/specs/equipment-and-maintenance/并行交接.md#apply-后的共同入口)由 B4 变更继续承接终局公开与历史准入。

[项目入口](../README.md) · [E2 协议](../world/README.md) · [调度规格](../../openspec/specs/simulation-event-scheduling/spec.md) · [接入表](../../openspec/specs/world-entity-state/接入记录.md#下游接入表)

## 新模块从哪里接入

| 需要什么 | 接入位置 | 负责方必须交付 |
| --- | --- | --- |
| 新事实或新关系 | [Contracts](contracts.gd)、[Definitions](definitions.gd)和领域声明 | 名称、版本、字段类型、约束、授权写入者、创建来源、用途投影。关系另有两端、容量和共同条件 |
| 已有用途的实际使用方 | [Installation](installation.gd) | 在工程装配处登记受信工厂、范围审批函数和必要提供方。地图、存档、UI、模型不能登记代码。D1、D2、E3、E5、B1、B2、B3 和阶段管理随对局装配 |
| 独立的时间工作 | [Agenda.Channel](agenda.gd) | 用各自的工作引用和代次登记。一次性动作声明到期，持续动作还要交安全上界，条件唤醒需来源。X3 只交有效可用时间 |
| 主动产生、读取或纠正事实 | [世界协议](../world/README.md) | 通过 E1 发放的 Reader 和自己的贡献处理。只有 E2 发布世界 |
| 持久进度 | [Session](session.gd)、[Vault](vault.gd) | 每个启用方交 `capture()` 及 `restore(state)`。不含闭包、设备宿主时间、线程、引擎对象或旧实例授权。新增必需状态更改版本 |

新负责方使用 `install_owner(role, factory, authorize, consumes)`。全新用途还需提供 `declarations[role]` 中的 `policy` 与 `declaration`。装配批准函数接收范围请求，按正式职责给出授权范围，拒绝时返回空值。内置职责和已登记的职责不可被同名覆盖。重复登记、无效工厂、缺少批准函数或重复订阅会使候选局装配失败。带点号的内部工作名由所属模块保留。负责方的 `install(issue, channel, content, restoring)` 只收到本方申请入口、调度端口和本方内容，按需定义 `connect_owners(resources)`。返回空字符串表示就绪，缺少哪项能力就返回具体原因。仅声明和登记不表示已有实际使用。

**授权范围。** E1 按清单选择提供方和用途。B1 与 B3 的 `input_for` 只交获准用途的签发函数。B3 自行绑定来源、阅读工作和记忆状态，C5 保管本人自感的连续记录，随 B3 同点存取。E3 建立每个保管方独立的媒体操作和辨认队列，绑定 D2 实物占用和 B2 辨认。G3 只取 G6 的 `lookup`。缺少必要消费入口或请求未登记的组合时，装配退回具体原因。关闭时撤回签发和媒体操作。B1 通过 E3 查询存储容量和领取辨认结果。B3 向 C2 查询文件是否仍可用。D2 按实物排他，按保管方和操作号共同释放。申请和恢复共用设备与身体资源计算。E3 恢复时按 E5 功能和冻结频道核对每项操作，D2 比对完整占用表后一次写入。E3 通过 E1 的 `Channel.pending_work()` 分别核对 B3、C2 的查阅任务与调度记录，每个入口只能取得本用途的工作。多占、漏占或错配均放弃候选局。C2 订阅 `E3.media` 时只发[文件操作](../communication/README.md#时间恢复与终局)，其独立进度仅随启用该用途的局保存。

## 建局、暂停与关闭

[Battle](battle.gd) 是工程登记的自动加载入口。`open(content)` 接收有版本、无可执行对象的内容。调用方按 [Definitions.origins](definitions.gd) 准备 `entities[来源][局内身份]`。人物出勤绑定由 C2 提供，环境与资源由 E1 提供，建筑由 H1 提供，车辆及部件由 H3 提供，设备由 E5 提供。设备定义见下文。没有合法来源则返回失败，不能用默认关卡或自动行动补齐。

创建和读档都在候选实例内完成。装配成功再替换旧实例。`status()` 返回阶段、对局、分支、运行实例、实际到达的模拟时刻及结算故障。`pause()` 先结清有效时段再停表。`resume()` 以设备当前时刻重新对时。`finish()` 结束后停止未来工作。关闭和换局废止原端口、票据和回调。

X1 的 `now` 是可推进到的上界。E1 在该范围内依次选最早到期、提前接触与帧末端。项目设置 `simulation/boundaries_per_frame` 只控制每帧消化的边界数，零表示不限制。未结时段在下一帧继续，暂停、保存和结束时先结清。该设置不改变游戏倍速。

## 时间工作

**同刻工作未结。** E2 已确认的独立结果只交付一次。共同物理作用缺少依据时，Agenda 保持未决票据、代次、连续区间及原提案，暂不调用这些负责方的 `settled`。Session 停表，`status().settlement_fault` 报告 `physical/` 和原因。此时 `at` 只表示已经到达，不能存档或结束。调用 `resume()` 时先处理原时刻，依旧缺依据则维持暂停并返回 `unsettled_location`。已经确认后才发现的内部状态损坏不能靠重复发布恢复。依赖最终位置的直接结果也由提供方标明 `after_physics`。D2 的等候申请在同刻结清后再检查本人是否仍在原处，随后才记录等候或中断。即使没有外部移动申请，E2 的 PhysicalCut 在放弃候选时仍交回本次运动构件与待定位置。Publication 从这些对象沿挂接和同批依赖暂缓相关结果，按最终宿主位置发布一次。

1. `plan(id, previous, due, payload, continuous, condition)` 只从运行中的所属端口调用。时刻为 X1 有效微秒。新工作前代为 0，改期提供当前代。返回票据含 `run / id / generation`。仅等条件时到期填 -1。传长期可重绑的业务引用，保留起始依据。
2. `cancel(ticket)` 和 `wake(ticket, condition, source)` 只影响本代。只允许原方用自己有权收到的事件唤醒。Agent 自定义条件由角色侧按已知材料解释。不能把全局变化当作角色提醒。
3. 连续工作实现 `limit(job, from, through, plans)`，结合本方同时拟运动交下一安全时刻。接触提前则缩短本段。未完成动作在新事实上继续。
4. `prepare(job, at)` 返回 `group` 和可选的 `continue`，或直接交 `result` 说明未生效原因。只提出结果，不在准备期间改期、写世界或调用模型。各方看到同一份已提交依据。
5. `settled(job, reply)` 获得实际结果。依赖该结果的工作可以在同一微秒进入下一轮。无进展的同项重入退回原方，禁止通过时序抢资源。通过 `result(id)` 取得当前代次和反馈。
6. 暂停期间不接收新的局内工作。X3 负责保存推理进度、剩余有效时长、外部迟到结果及是否放弃。恢复后按剩余有效时间登记，不能把后台完成时刻倒填成局内完成时刻。X3 尚未装配。

## 已有业务交接

### 本人决定与持续行动

C1、C3 调用 `resources.D1.call(proof)` 取得 `transfer`、`delegate` 和 `joint` 三个本人操作。C4 调用 `resources.E4.call(proof)` 取得个人估算入口。批准方必须给出本局有效的 `observer` 与 `term`，可限制 `run` 和首个不可用微秒 `until`。入口按原证明复核，失权、换任或换局后不能借用旧入口。证明不写入存档。角色调用与选择仍待 C1、C3、C4 接入。

- 联合入离座前，每名主动参加者提交 `joint.call(id, revision, until, intent, max_risk)`。行动号在本局唯一。本人修订号递增。截止微秒包含在内，最迟到签发任期的最后有效微秒。空意图撤回。旧修订返回 `obsolete`，同号不同意图返回 `conflict`。实际改案使用新行动号。
- 共同意图只含 `actor / slot / enter / method / participants / cargo / area`。依次为主行动者、目标席位、是否进入、方法、其他主动参加者、有序货物身份和世界空间的协作范围（有体积的 AABB）。本人由 E1 绑定。批准方的 `known` 须覆盖本人以外的成员、席位和货物。撤回自己的选择不要求重新取得对象资料。命令、送达和名单都不能代签。引擎生成执行资料，成员无须提交轨迹、许可票据或调度代次。
- 每个人给出非负风险上限。联合方法的 `modules.E3.methods[method].risk` 必须给出非负数或上下界。E3 取方法与本次改道风险上界的较大值。缺少依据返回 `missing_risk`，缺人、越界、失权或超限返回 `consent_required`。D2 结合入座许可截取最早有效期限，离座局部坐标先变换到世界空间。
- E3 启动、续行和提交时复核。晚答或技术等待后，保留剩余路段的时长、相对时序和终点，从当前位置重新核对。调度票据可变，期限不延长。受阻、撤回或失效保留已生效部分。是否继续等候由本人选择。
- D1 共同决定格式 3。转让使用 `transfer.call(slot, permit, holder, recipient, agree, revision)`。联合行动、绕行和转让分别按本人、任期和事项保留最高修订至原任期上界，撤回可以早于旧答复。撤回即失权，缩期或释放不清除修订次序。旧格式仅在三类决定均为空时可恢复。原挂起记录若无续行时限和依据则拒绝恢复。换局重发本人入口。
- `recorded` 只表示本人的选择已登记。最后一份有效选择到达时 D1 通知 E3 的 `joint_changed`。引擎内部的联合票据使用 `joint/` 前缀，独行入口拒绝使用此前缀或指定其他主动成员。E3 按当前姿态和席位生成局部协同运动。入座时先核对已有预留，无预留则通过 D2 申请，结清后重新取得现场。主行动者改变席位关系，同伴按同一位移保持相对位置。E4 的重叠和扫掠仍可阻止动作。共同意图不能自行变成另一条路线，消息和模型回执不移动任何人。
- 内容在 `modules.E3.methods[method]` 中按支持的方向声明 `enter`、`exit`。每项含席位局部目标变换 `endpoint`、终点姿态 `pose`、队形 `formation`、方向 `direction`。E4 同名方法给出实际速度、距离和队形限制，协作者与货物间距受 `max_spacing` 或方法触及距离约束。缺少几何、风险或方法依据不得强行执行。冲突和感知分别交 D2、B2，选择方不会因后台查询直接得知现场。
- E3 保存待结许可和挂起动作。挂起时以同一调度号安排到期处理，联合动作最迟在已无法按期完成的首个微秒退出。现场有新提交或运行恢复时，自动按剩余区间续办，票据换代不改变期限。撤回、失权、越界、超风险或不再能按时完成时结束，保留已走区间。引擎为这次行动申请的席位在中止时释放。若已有实际进度且 D2 确认本人受阻，可保留原许可至原期限供本人选择等候。原先自行取得的许可仍由原持有人管理。C1、C3 和 C4 的实际使用仍由各自负责。

**D1 → D2 → E3**　[同意](../action/consent.gd)入口在装配时按出勤者绑定，只有该主体的决定可送入。双方各自确认同一资源、许可、原持有人与受让人。D1 要求个人预留、无指定命令且不影响承诺。D2 的 `reserve / transfer / withdraw` 处理申请、改派和撤回。期限包含最后一微秒，过期工作只处理原凭据。已有实占需要完成实际离开。D2 提交 `redeem` 和 E3 的位置变化共同生效。实际角色的通信协商和决定来源仍归 B1、C1、C3。

### 空间与业务入口

**G6 → G3 ↔ E2**　[Installation](installation.gd) 默认登记 [G6 的几何目录](../resources/README.md)和 [G3](../spatial/README.md)，给 E2 绑定 `review`。对局推进、保存前同步空间，历史只读，暂停禁止交付，装配失败保留原局。G3 需要 E2 的投影版本 2，几何规则与 G6 文件格式各自为 1。

**E4 与各方的接线**　[正式接口](../traversal/README.md)由 Installation 安装。C4 订阅 E4 后只得按人签发的估算入口。C1、C3 向 D1 订阅本人授权入口。E4 的 E2 投影版本 3 与 G3 的投影版本 2 各自维护。Agenda 在共同时间边界更新个人端的有效微秒，不交世界提交号。X2 要求候选实例的职责和内容版本相符。

**E3 → E4、G3 → E2**　[入离座](../action/occupancy.gd)按实际尝试调用 travel，E3 的 sweep 与 E4 的 clearance 分开取权。局部预留在 [D2](../action/reservations.gd) 经 assess 发起 overlap。共同区间缩短时，先统一终点，再让各连续工作重取相符的依据。E3 提交 holds 和新支承条件。E2 复核后才可与 D2 共同生效。等待不形成接触。正式关卡、C4 和角色来源另记。

**E5 → B1**　[装备](../equipment/equipment.gd)按 `equipment[model]` 取内容定义。`functions` 定义每种功能的有效耗时、消耗和可选刺激，实物单独持有各功能可用状态与余量。`maintenance[function]` 按步骤声明技能、耗时、材料与数量。每步分别提交，已消耗和已完成部分保留。交接和替换保留原件身份。涉及物理几何的变动必须复核。

[B1 正式协议](../communication/README.md)由 E1 在本局签发分用途入口。E3 驱动真实操作，D2 共享资源占用，E5 核对宿主、功能和消耗，E2 同组确认。B1 只推进已生效的片段。结清顺序沿用建筑、空间与 B2 观察，随后 B1 采用 E3 交回的 P11 辨认结果。独立的[共同存档约束](communication_checkpoint.gd)核对在途工作与 E2 待领项，H2 建筑存档沿原入口处理。

[B3 正式协议](../memory/README.md)由 E1 在 B1 之后装配和结清。受信批准通过 [memory_access](memory_access.gd) 分开签发，B3 不取得世界读取权。C2 按本人取得身份与任期，C5 只交本人自感。B2 观察和 B1 提示、实读、收权分路领取。E3 阅读档案与私注独立绑定 P11，和 B1 共用设备资源。保存与恢复见[共同游标与时间](memory_checkpoint.gd)。局内不可从 `Battle.memory_history()` 取得任何角色的记录。

**身体和心理**　[H4](../health/README.md)独立发布身体条件。[C5](../people/limitations.gd)只处理心理限制。E1 以 before_observation 领取 T12 必需后继并处理临界点。按人持有到期时间。必需工作尚未完成时不通知观察者，不推进下一边界。战役出勤和地点由 [Vault](vault.gd) 一次封存。

## 个人感知的受限入口

[Installation](installation.gd) 已装配 [PersonalAccess](personal_access.gd)。E1 的事发来源签发和本人反馈领取由同一份出勤权限约束。B2 已在 `install_owner` 声明消费 `G3 / D2 / E3`，由出勤审批方决定本人和有效感官。[ObservationAccess](observation_access.gd) 提供个人条件、出勤审批、历史眼位和按范围的表面投影。B2 由 [Agenda](agenda.gd) 的 `after_settlement` 在同刻任务结清后驱动。

| B2 怎样调用 | E1 的约束和结果 |
| --- | --- |
| 经安装时的 `issue.call(scope)` 取得 E2 的本人 reader | 审批给出 `observer / since / until / range / precision / senses`，局内出勤编号、有效微秒和米。授权的 `observation[sense]` 可限定局部 `offset / direction / half_angle`。只在 `discovery` 指定可独立发现候选的感官 |
| `resources.G3.call(reader, {sense, ref, basis})` | 先用同一 reader 实际取 [stimuli/2](../world/README.md#局部刺激给-b2)。只交原笔引用和接触段内的精确截面。E1 用 E2 的 `stimulus_source` 解析，校对主体、接触时段、感官及距离，把真实来源只绑定给 G3。成功返回 `ok` 和 `port`。禁止调用方填坐标 |
| `port.observe` 与 G3 的续取、取消 | 按 [G3](../spatial/README.md) 的观察格式带上同一人、感官、`point = basis` 和 `source = "signal"`，不带终点。该端口必须指定来源，不能兼做范围发现。每次续取都重核原授权。全部使用完再 `reader.release_stimuli(through_seq)` 释放已处理的原笔 |
| `resources.G3.call(reader, {sense})` | 只给已批准的独立发现用途。不能通过此入口指定另一个真实声源。本人身体反馈不需要几何查询 |
| `resources.D2.call(reader)`、`resources.E3.call(reader)` | [本人反馈 v1](../action/README.md#领取与确认-v1) 绑定同一出勤者，处理待领与逐项回执 |

无权、过期、缺依据和请求错误回 B2，不能形成个人观察结论。读档从原材料重领接触段、重签权限。[B2 接口](../perception/README.md)列出正式内容、读权、分路确认和存档要求。`Battle.perception_history()` 只供已结束对局或只读历史使用。

## 存档和历史

`save(path)` 使用 `user://` 下的清单，历史段留在 `user://world-segments/`。保存点包含对局和分支、内容与规则版本、X1 时刻和暂停状态、调度代次及待办、世界基准与追加段、待领记录和各方状态。先写独立段，再通过同目录临时文件替换清单。迁移存档需要连同引用的历史段一起保留。

`load_slot(path)` 从基准装入已确认的差异，建立新运行和分支。已完成动作不重新提交。只读历史用 `load_slot(path, true)`，停表并关闭调度。只读模式不等于已交付玩家回放界面。本次会话清单仍为 `session/2`。世界历史为 `world/3`，D2、E3 声明为 3。旧世界历史和旧反馈进度缺少原作用或领取依据，拒绝载入。缺段、版本不符或任何启用方无法恢复时保留原局、原档。
