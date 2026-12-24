# 正式开发任务

[范围](proposal.md) · [影响](impact.md) · [概要](design.md) · [详细设计与用途](detailed-design.md#逐用途交接) · [规格](specs/依据.md)

**实施四，修订 4.1 通过独立设计复阅，六个开发组和[整体交付](review.md#整体交付审阅)均通过独立静态审阅。X3 本模块已交付，未归档。** 交叉任务以[首发组合与四线交接](首发组合与并行开发.md)为准。 任务号引用同一份详细设计 J01–J18，完成依据是对应原方、实际调用和结果去向，实施后在各项旁补真实位置。各组按顺序承接，组内先提供再采用。全部为重要组，按组独立审阅其列明边界及直接调用方后再进入依赖组，最终另审整体。保留各组独立回退范围。未完成共同切换前不向正式对局开放半套能力。

## 1. 获准的两个本地模型能同时就绪

前置为现行运行装配与当前 G6 资源边界。重要原因是本组决定本局可以使用哪些资源以及历史实例的权限。审阅发行、G6、X4、X3 的准备顺序、失败释放和候选隔离。整组回退，最早影响第 2 组。不覆盖实施二的 G6 车辆供给。

- [x] 1.1 发行按 R1、R2、J01 交完整的真实可部署组合、后端兼容清单、适配和模板版本、用途与资源参数，明确受信来源和缺项原因。 [发行清单](../../../game/inference/mac-mlx-text-v1.json)与[安装器](../../../distribution/mlx/install.py)。
- [x] 1.2 G6 按 R1、J01 在 begin 冻结批准资产，经 model_bundle 只交给 X3。拒绝来自内容和存档的代码或任意位置。 [G6.begin](../../../game/resources/entry.gd)与[冻结目录](../../../game/resources/model_catalog.gd)。
- [x] 1.3 X4 按 A1、J02 从启动入口向 attach 交不可更改的运行用途，保持原方权限与激活边界。 [Session](../../../game/runtime/session.gd) 的 start 与 [Assembly.connect_all](../../../game/runtime/assembly.gd)。
- [x] 1.4 X3 按 I1、J01–02 采用模式和精确组合，分别办理新局、原组合续玩与跳过加载的历史准备。 [X3 入口](../../../game/inference/entry.gd) 的 begin、progress、ready，旧版转换由第 5 组承接。
- [x] 1.5 X3 按 R2、I1、J12 接单个 Python 3.11 MLX / Metal 真实本地进程，完成两类权重的加载、能力确认和两个模型同时在内存的就绪反馈。 [Pool](../../../distribution/mlx/worker.py) 的 load 与[本地进程](../../../game/inference/local_process.gd)回报。
- [x] 1.6 X3 按 R2、I1、I4 在全进程 12 GiB 与设备可用上限内核算加载及持续峰值，保留游戏、渲染、快选和未完规划空间，返回可用组合或资源缺口。 [Pool](../../../distribution/mlx/worker.py) 的 admit、account 与[准备额度](../../../game/inference/README.md#资源口径)，派发实耗属第 3 组。
- [x] 1.7 X3 按 I1 处理多候选只读权重引用、私有工作区、失败和取消。只释放本次持有的资源，原局不受影响。 [本地进程](../../../game/inference/local_process.gd)的 acquire、release 与[Pool](../../../distribution/mlx/worker.py) 的 serve。
- [x] 1.8 X4 按 A1、J02 在唯一实例切换提交后发布通用生效信号，覆盖取消、暂停候选和只读历史，保留开局结清。 [Battle](../../../game/runtime/battle.gd) 的 continue_open 与 [Session](../../../game/runtime/session.gd) 的 commit_activation。
- [x] 1.9 X3 按 A1、J02 只在收到本运行的提交许可并处于运行期才开放材料、通知和派发，杜绝候选首轮外送。 [X3 入口](../../../game/inference/entry.gd) 的 _commit、can_dispatch，后续组逐入口采用。
- [x] 1.10 X4 按 A3、J02 退出活动原局的同步加载等待，保留无原局的入口语义，反馈分批受理和取消路径。 [Battle](../../../game/runtime/battle.gd) 的 _sync_status 与分批入口。
- [x] 1.11 X3 按 I5、J01b 交受信设置的现时许可版本、按用途启用和撤销入口，暂停仍可收窄权限，不从档内恢复许可。 [X3 入口](../../../game/inference/entry.gd) 的 remote_policy，首发无获准远端。
- [x] 1.12 X4 按 A3、J02b 与实施三 S1 合用 begin_restart(instance)，核当前身份及原起点，保留继续、取消和失败保局。 [Battle](../../../game/runtime/battle.gd) 的 begin_restart 与 [Session](../../../game/runtime/session.gd) 的 check_reopening 已采用 [X2 的确认与拒绝](../../../game/persistence/campaign.gd)。独立局可重开。战役选点和发布仍待实施三 1.4–1.5 及实施二 6.8。

## 2. 每次计算只能服务获准的本人和用途

[入口](../../../game/inference/entry.gd) · [Work](../../../game/inference/work.gd) · [Protocol](../../../game/inference/protocol.gd) · [LocalProcess](../../../game/inference/local_process.gd) · [Execution](../../../distribution/mlx/worker.py) · [复阅范围](review.md#apply-第-2-组--角色请求与本地计算)

依赖第 1 组。重要原因是新增对外操作和外送边界。审阅从批准来源到原始答复、领取和撤销的完整路径。请求与回报同组回退，最早影响第 3 组。B3 的使用和加工接线在第 4 组共同启用。

- [x] 2.1 X3 按 I2、J06–07 绑定调用方和本人批准，限制岗位、时段、材料、工具及可见范围，无有效回送途径不受理。 入口的角色绑定与 Work._approve。
- [x] 2.2 X3 按 I2 维护工作、代次与尝试，给出同键幂等、冲突、替换、撤回和关闭后的防重结论。 Work._submit、_parent、close_job。
- [x] 2.3 X3 按 I3、J06 提供 choose，保持完整文本、结构和当轮方法对象映射，退回不完整、冲突或超长输入。 Protocol.validate、payload 与 Work._context。
- [x] 2.4 X3 按 I3、J07 提供 plan，分别绑定岗位、授权工具和本轮材料，不直接执行工具或发令。 新轮唯一绑定父尝试，保留初始期限。 Work._parent、reply 与 Protocol 的反馈检查。
- [x] 2.5 X3 按 I3、I5、J12 交本地真实推理输入，划分尝试、段、批内行及缓存。无法隔离时关闭相应复用。 入口 dispatch、receive，LocalProcess.send 与 Execution.infer。
- [x] 2.6 X3 按 I5、J12 对启用的远端执行逐来源许可交集、最小发送、限时及撤销。缺许可不得发送或自动重发。 首发只批准本地，remote_policy 拒绝启用，dispatch 无外送通道。
- [x] 2.7 X3 按 I3、J13 解析快选标识及各候选分数，保留原答与无效、并列状态，不代选。 Protocol._parse_scores 与 Execution.choose。
- [x] 2.8 X3 按 I3、J13 将规划输出限定为获准结果或单次工具意向，未知操作返回原申请者。 parse_plan、Protocol._parse_plan 与 Work.deliver。
- [x] 2.9 X3 按 I2、J14 按完整主体与轮键交就绪通知、原方领取与确认位置。处理未确认重领、失权和回送失败。 Work.notify、reply、_locate。
- [x] 2.10 X3 按 I2、I5、J14 交 withdraw 和替换反馈，阻断旧尝试与后继段，不抹去已发生的使用。 Work.withdraw、close_job 与入口 dropped。
- [x] 2.11 X3 按 I5、J01b、J12 在发送交接原子采用当前许可和指定路由，停用立即取消未发部分，已外发未知不得重发。 首发设置不能扩大白名单。dispatch 每段只交同一批准本地路由，外送未启用。

## 3. 算力按需分配，已到结果不会因推进跨度而错失

[时间与回交](../../../game/inference/timeline.gd) · [容量](../../../game/inference/capacity.gd) · [收件](../../../game/inference/inbox.gd) · [Session](../../../game/runtime/session.gd) · [Agenda](../../../game/runtime/agenda.gd) · [复阅](review.md#apply-第-3-组--分配与时序)

依赖第 2 组。重要原因是共同时间与并行交付。审阅从 X1 时段、X4 截点到 X3 排期、占用、时效、同刻交付和中断。整组回退，最早影响第 4 组。现有 agenda 的载具作用、结清与 refresh 保持原职责。

- [x] 3.1 X4 按 S1、J03 增加通用推进前收件，覆盖正常、恢复首轮、暂停最后推进和分批推进，明确同读数先后。 Session._advance 的 ingress 与 cutoff。
- [x] 3.2 X3 按 I6、J03 接收完整入站范围，隔离迟到、错行与旧实例，按设备区间和有效时间求每段最早可用点。 Inbox._read、seal 和 Timeline._accept。
- [x] 3.3 X3 按 I4 计各物理池和每人、每方、全局的队列及在途上限。资源不足明确拒绝，不积压可选加工。 Work._admit、Entry.draining、Timeline.spare_capacity。
- [x] 3.4 X3 按 I4 估算剩余用时并按有效机会、实际服务量和等待轮转，保留两类前台的推进机会。 Capacity.select、account、_rank。
- [x] 3.5 X3 按 R2、I4、J12 约束批量、长输入、生成与不可中断段，逐段复核和释放实际设备占用。 Capacity.select、Execution.choose 与 plan。
- [x] 3.6 X3 按 I6、J04 采用本方票据登记条件、时限和段回执，处理重复、暂不可用、晚到及无进展。 业务截止、设备故障及段触发分票，保留原端点语义。 Timeline._ticket、_supply、_disable。
- [x] 3.7 X3 按 I6、J05 在必要作用结清后处理失效、重新核令和原方交付，反馈不绕过同刻后继。 Timeline.after_settlement、Work.notify。
- [x] 3.8 X3 按 I6、J03–05 在暂停中暂存已返内容，恢复以剩余有效时长重新开放，排队与计算不重复计时。 Session.resume、Timeline.collect 与 _accept。
- [x] 3.9 X3 按 I5、J12–13 收束后端故障、取消和有限重试。不可停段退出前仍计占用，不能借重试延长期限。 Timeline._send_failed、_fail_batch、_disable。
- [x] 3.10 X3 按 I7、J13 按实际消费、原答、尝试与时间形成最小凭据，保留未知范围，不以派发代替实送。 Timeline._failure、_redact、_finish。正文授权仍待第 4 组。
- [x] 3.11 X4 按 S1、J05 与实施一 U07 合用同点结清及观察续点，交原方更新后的核对位置和本次已追平通知。 沿用 Agenda.resolve_observers、_notify_settled 与 D2.assign。D4 前驱共同切换见 6.4。
- [x] 3.12 X3 按 S1、J05、J12 接用同点核对及追平条件，处理撤权后才开放实际派发，暂停末次推进不得派发。 Session._advance、Timeline.caught_up、Inbox.submit。

## 4. 通信和记忆可独立使用或放弃加工

依赖第 3 组。重要原因是逐人、逐端点的材料权限和实际取用。审阅 B1、B3、X3 双向使用、协作失败及旧条件退出。两条路径分别成组内完整切换，回退同时恢复对应提供及采用方。最早影响第 5 组。

- [x] 4.1 B1 按 T1、J10 在原端点生成限定的待领、失效通知及复核依据，按地址和申请分别限制正文。 Access._request_processing。
- [x] 4.2 X3 按 R2、T1、J10 绑定通知与本人批准，采用 process 页，接住或明确退回后沿原序确认。 Work.device_event / Materials.device。
- [x] 4.3 X3 按 T1、J11 只在本地处理获准实际片段，交原范围、缺口、结果或不可用及可核对实送回执。 Execution.plan / Materials.finish。
- [x] 4.4 B1 按 T1、J11 退出仅核字段非空即可接受加工回执的专用条件，保持独立原件及其他消息规则。 Access._answer / Materials.verify。
- [x] 4.5 B1 按 T1、J11 核实凭据和当前读权，独立处理派生版本、展示、留存和取消，不能代替实际阅读。 Access._saved / Records.portion。
- [x] 4.6 B3 按 M1、J08 退出无申请号搜索和将端口存在视为实际可完成的路径，保留原文回交。 Processing.request / Service.bind_processor。
- [x] 4.7 B3 按 M1、J08 提供按指定编号限权的领取、状态和当前材料复核，未领取有确定结束点。 Processing.scope / Work.update。
- [x] 4.8 X3 按 I3、M1、J08 接 P14，申请、每段继续、返回及工具往返按当前材料复核，失效拒用旧上下文。 Materials.view / Work._context。
- [x] 4.9 X3 按 M1、J08 提供 organize 并领取指定 P9 申请，无余量明确退回，禁止跨包访问。 Work.organize / Timeline.spare_capacity。
- [x] 4.10 X3 按 M1、I7、J09 按实际送入的引用回交 used，P9 另交领取号、排序或收束原因。 Materials.record / used / finish。
- [x] 4.11 B3 按 M1、J09 核对排序与实际回执，落实 finish_processing 和关闭后访问范围，未获准时不给旧正文。 Processing.evidence / Service.finish_processing。
- [x] 4.12 B1 修复 T1、J10 处理端点凭据。退出仅按岗位和用途替换及 X3 非分页发起，分别核设备、代次与申请，保留 B3 申请。 Permissions.issue / Access.source_device。
- [x] 4.13 B1 修复 T1、J10–11 处理资料留存。退出日志、页、去重、派生件与历史的超范围正文。仅按原授权留存和展示。 Access.resolve_live / Experience.add。
- [x] 4.14 B1 修复 T1、J11 派生件的编号、缺口和完整性，禁止泄露未发或未辨认内容。 Records.derived / Materials.finish。
- [x] 4.15 B1 修复 T1、J11 回复交接。阻断派生件投入原回复通道，保留实际阅读和有效原回复。 Access.completed / _adopt。
- [x] 4.16 B3 按 M1、J08 交 material_scope 逐来源外送、留存范围和失效依据。缺证只收窄相关用途。 Materials.dependencies / Processing.scope。
- [x] 4.17 B3 修复 M1、J08 单笔撤权通知和终态重入，晚取消不得改写已采用结果。 Service._revoke_closed / Processing.request。
- [x] 4.18 X3 按 M1、I5、J08 逐段采用申请、材料和来源许可交集，接收单笔撤权并阻断对应工作。 Work.revoke_operation / review_active。
- [x] 4.19 B3 按 M1、J09 提供 input_evidence 受限实送核对，按同次尝试逐段合并覆盖，失权后不返正文。 Processing.evidence / used。
- [x] 4.20 X3 按 I7、J09 给出每段已证实、未知或未交的对应位置，区分历史登记与当前采用。 Execution.encode / Timeline._finish。
- [x] 4.21 B1 按 T1、J11 合用实施一真实新因果唤醒，避免重复消费同刻期限。 B1 Service.request / _wake。
- [x] 4.22 B3 按 M1、J09 对有新作用的回交另立原因并合并待办，纯回执不重复唤醒。 B3 Service.request / finish_processing。
- [x] 4.23 B1 按 J10、U14 由实际换版方一并切换 give 和所有已接 needs，保持用途批准与内部格式 1。X3 按先后顺序采用同一装配版本。 B1.give / B3.needs / X3.needs v2。
- [x] 4.24 E5 按 P2a 先交已发生操作的 matches_endpoint v1。B1 在 4.1、4.5、4.12、4.13 按本次绑定复核，保留新操作的实际功能要求。局部退回见[修订 4.1](detailed-design.md#修订-41--j10-与-j11-的端点身份)。 Endpoint._binding / matches_endpoint / Access.approved。

## 5. 保存、续玩和复盘各自保留真实进度

[X3 分片](../../../game/inference/checkpoint.gd) · [工作](../../../game/inference/work.gd) · [记录](../../../game/inference/timeline.gd) · [B1](../../../game/communication/checkpoint.gd) · [B3](../../../game/memory/checkpoint.gd) · [X2](../../../game/persistence/archive.gd) · [装配](../../../game/runtime/assembly.gd) · [共同点](../../../game/runtime/session.gd) · [审阅](review.md#apply-第-5-组--同点保存续办与封存)

依赖第 4 组。重要原因是状态、旧档和权限迁移。审阅 X2 原证明、X4 恢复对照、各原方双向依据、历史和分支。旧格式读取与现格式发布须成套回退，保留原件。实施三管理外层，最早影响第 6 组。

- [x] 5.1 B1 按 T1、J16 保存并交设备申请、领取及确认证明。恢复重新核令，只重交获准的未结通知。 B1.device / Access.processing_page / Service.collect。
- [x] 5.2 B3 按 M1、J16 保存并交申请、包版本、实送和采用证明。按 claim_state 原方换签，不复活旧领取。 B3.processing / Processing.request / Work.materials.memory。
- [x] 5.3 X3 按 I8、J15 在同一截点交完整分片和无正文证明。按保留资格区分可恢复原答与不得留存的工作。 Checkpoint.capture / _restrict / _allowed。
- [x] 5.4 X3 按 I8、J16 对回本方 X4 待办和结果，排除多余、缺失、时刻或触发依据错配。 Checkpoint._tickets / Agenda.matches_work。
- [x] 5.5 X3 按 I8、J16 核对 B1、B3 原方进度与未确认位置，缺证退回对应来源。 Checkpoint._account / _corresponds。
- [x] 5.6 X2 按 K1、J15、J17 接收新增分片和证明，仅放行登记的旧组合转换，保留原用途、原证与失败反馈。 实施三先交则直接采用，否则在同一入口前移原方能力。 Archive.admit / decode / _upgrade。
- [x] 5.7 X3 按 I8、K1、J17 在原版本可证时给出明确迁移和预期证明，不能解释的工作拒绝恢复。 Checkpoint.prior / Entry.begin / restore。
- [x] 5.8 X4 按 K1、J17 重收同点证明交 X2，收到一致结论后才允许正式切换。失败保留原局。 Session._prepare / Archive.compare。
- [x] 5.9 X3 按 I8、J17 重签，按等待、已完成待时、未确认和已确认分别恢复，历史不重新交付。 Checkpoint.resume / _rebind / Work.notify。
- [x] 5.10 X3 按 I8、J17 对未完成工作区分续办与允许重算，保留原期限、已耗时间、新尝试及未知外送限制。 Timeline._failure / Work.restart_attempt / Checkpoint._rebind。
- [x] 5.11 X3 按 I7、J18 交后续申请方可查的无正文核对记录和受限的逐次凭据，分别标明不可还原范围。 Timeline._finish / Checkpoint.summary / projection。
- [x] 5.12 X2 按 K1、J18 接受受限记录并在共同点封存，限制回放用途、保留局后缺口。 Session._snapshot / finish / Archive.prepare / permits。
- [x] 5.13 X3 按 I8、J17–18 在终局、换局和关闭时停发停领，重复封存沿已成结论，不泄露上下文。 X3.phase / close / Session.finish。
- [x] 5.14 B3 按 M1、J16 先退出恢复中无条件把已领取改回排队的旧处理，保留原时间及领取依据，再由 5.2 接替重签。 B3.Service.restore / _prior_claims。
- [x] 5.15 X4 按 A2、J16、J18 在装配中匹配原方和接收者声明，按同点定向交投影，退出对增项后来源的整份转发。 Assembly.connect_all / evidence。
- [x] 5.16 B1 按 A2、T1、J16 分开 X3、B3 与 B4 的核对范围，不改变既有接收者的原用途。 B1.manifest / proof / Checkpoint.device。
- [x] 5.17 B3 按 A2、M1、J16 独立交 X3 加工核对和 B4 原简报依据，禁止跨用途传递。 B3.manifest / proof / Checkpoint.processing。
- [x] 5.18 X3 按 A2、J18 提供限原申请方和本次工作范围的核对投影，缺资格拒绝领取。 Checkpoint.projection / Assembly.evidence。
- [x] 5.19 B1 按 K1、J17 解释旧端点与页位置，核原始回执、未派或已结束依据并交转换预期。禁止按当前设备猜旧授权。 B1.Checkpoint.prior。
- [x] 5.20 B3 按 K1、J17 核旧包、申请、实送和领取历史并交转换预期，不能以当前结果重造旧承诺。 B3.Checkpoint.prior / from_processor。
- [x] 5.21 X2 按 K1、J17 唯一比对原版与转换预期。禁止清单自报空开局，旧无清单例外先核原方和 X3 依赖。 Vault.load_slot / Archive.compare / admissions / B4.mount。
- [x] 5.22 X3 按 M1、J16–17 消费新签与原领取对应，接续确认、迟来实送和有效答复，不因换签再派发。 Checkpoint._rebind / Processing.belongs / used / request。
- [x] 5.23 B3 按 A2、J16 声明 B1 个人领取核对 v1 并用 streams 参与原一致性判断，退出对该来源的整份领取。 B3.manifest / Checkpoint.consistent。
- [x] 5.24 B4 按 A2、J16 声明并接收 B1 玩家报告 v1 的 reports、coverage，保留逐行与联系核对。 B4.manifest / reconcile。
- [x] 5.25 B4 按 A2、J16 声明并接收 B3 本人简报 v1 的 briefing，保持原范围和位置核对。 B4.manifest / reconcile。

## 6. 正式产品共同开放

[受信清单](../../../game/product.gd) · [X3 入口](../../../game/inference/entry.gd) · [D4 目标结算](../../../game/command/objectives_entry.gd) · [X4 接入](../../../game/runtime/README.md#x3-共同登记) · [模块进度](../../../模块概要设计/模块概要设计.md#模块进度依据)

依赖前五组。重要原因是多模块同时生效。独立审阅启动、现有 B1/B3 实际路径和跨组资源释放。产品登记、各新增声明及相应旧条件退出必须一起交付，回退须成套恢复上一完整组合，不删除已写档案。后继为整体交付及下游采用。

- [x] 6.1 X3 按 J01–J18 从自有入口登记需要和提供的操作、批准、分片、工作及释放顺序，禁止把对象内部接线交给 X4。 X3.manifest、begin、mount、ready、_commit 与 close，LocalProcess.release / _pump。
- [x] 6.2 产品方在受信清单接入 X3，按 A1、R1 及 I1–I8 共同开放已具备的路径。缺 C1/C3 时仍可独立就绪，不制造请求。 Product.BUILD、G6.begin、X3.ready / authorized，当前无 C1/C3 调用。
- [x] 6.3 各原方按实际提供、调用、采用及拒绝位置更新公开接口、[交接](../../../模块概要设计/跨模块交接.md#x3-模型推理与算力调度)、模块进度和图谱，仅记录有依据的状态。 [公开说明](../../../game/inference/README.md)、[双向进度](../../../模块概要设计/模块概要设计.md#玩法接入进度)、[分期图](../../../模块概要设计/模块依赖图.html#X3)与[架构图](../../../游戏架构图谱.html#progress)。
- [x] 6.4 装配方按 A1–A3、S1、J02、J05、J10 共同启用运行提交、分批准备和定向核对，按实施一实际版本联结 B1.message，缺任何必需交付不得开放。登记 X3 的同时把 D4.goals 前驱由 D2.assign 移到 X3.results，继续由 D2.assign 先行。 Battle.continue_open、Session.commit_activation、Assembly.evidence、B1.message v2、D4.ready。

## 承诺与采用

| 承诺与条款 | 详细设计用途 | 提供任务与入口 | 消费任务、采用及失败反馈 | 独立完成依据与接入状态 |
| --- | --- | --- | --- | --- |
| 常驻 R1、R2、A1、A3、I1 | J01–02b | 1.1–1.3、1.8、1.10、1.12 安装与准备 | 1.4–1.7、1.9 真实驻留或明确拒绝 | [第 1 组静态复阅通过](review.md#apply-第-1-组--双模型准备)。6.1–6.2、6.4 已登记，运行峰值未知 |
| 外送 I5 | J01b、J08、J12 | 1.11、4.16 受信许可与依赖范围 | 2.6、2.11、4.18 逐次核令与撤销 | 首发无远端，已交设置入口及路由拒绝。仅本地按原材料与递归依赖核对 |
| 时间 S1、I4–I6 | J03–05、J12–13 | 3.1、3.11 及已有票据、2.5–2.6 后端 | 3.2–3.10、3.12 到时核令，迟回不采 | 时序与设备侧已交。6.4 已将 D4 前驱改为 X3.results |
| 两类角色 I2–I3 | J06–07、J14 | 2.1–2.10、4.8 受限申请到领取 | X3 实际解析，原方撤回或待领 | [第 2 组本地接口](../../../game/inference/README.md#角色调用和回交-v1)已交，时序和角色采用另列 |
| 加工 T1、M1 | J08–11 | 4.1、4.6–4.7、4.12、4.16–4.17、4.19 各原方 | 4.2–4.5、4.8–4.11、4.13–4.15、4.18、4.20–4.23 返回或原件保留 | 两条路径均已登记。B1 处理事件已接。B3 申请人仍待 C1/C3 |
| 恢复 A2、K1、I7–I8 | J15–18 | 3.10、5.1–5.3、5.11、5.14–5.20 | 5.4–5.10、5.12–5.13、5.21–5.25 核对与封存 | X2 同点限定封存已接。局后评阅另案 |

## 后续消费方

| 提供方与用途 | 谁在何时调用 | 结果怎样使用、失败回谁 | 当前状态与后续变更归属 |
| --- | --- | --- | --- |
| C4 方法 → C3/C1 | 本人面对新取舍时取可知方法及版本 | 缺项退 C4，不能拿真实世界补齐 | C4 及角色变更待承接 |
| X3 J06、J14、J18 → C3 | 本人需要判断时提交、领取、采用和存取核对 | 确认合法意图后交 D1，失效由本人复查 | C3 待接，非逐步调用 |
| X3 J07、J14、J18 → C1 | 岗位复查时逐轮申请、核对并采用 | 工具、核权、命令仍经原方，失败由 C1 收束 | C1 待接 |
| B3、X3 J08–09 → C1/C3 | 有明确整理用途时传指定申请和处理反馈 | 未受理回 B3 关闭，不阻断原文 | 申请人一侧各自接入 |
| X2 限定记录 → 局后评阅 | 封存获准后按个人、指挥和全局视角读取 | 缺项只限制相应用途，不向本局回传 | 持续训练提案待接，不在本案实施 |
| X4 A3 与 X3 J01b | G1、G2 触发打开或设置用途时 | 分批按新建、读取或携带原实例的重开受理，继续或取消，未获实时授权保持本地 | G1/G2 后续界面采用，受信入口由本案提供 |
