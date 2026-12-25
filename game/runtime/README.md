# X4 对局运行与调度

[游戏入口](../README.md) · [可信模块清单](../product.gd) · [接入记录](../../openspec/specs/battle-runtime/接入记录.md) · [跨模块交接](../../模块概要设计/跨模块交接.md#运行底座与公共能力)

[Battle](battle.gd) 是唯一 Godot 自动加载入口。X4 维护实例、活跃阶段、用途连接和工作时机。E1 提交开局内容与环境变化，E2 决定哪些作用实际成立，D4 给出终局依据，X2 发布完整存档。人物是否已理解或同意，由相应业务方根据证据决定。

## 新模块从哪里接入

1. 在模块目录实现 [Participant](participant.gd) 的独立入口。在 [product.gd](../product.gd) 添加可信脚本，地图和存档均不能指定构造器。声明中的模块版本和操作版本默认均为 1，世界来源版本另交 E2。
2. `manifest()` 给出唯一 `id`、需要完成准备的前置 `after` 和实际部署顺序 `deploy_after`。双向调用只声明在 `needs` 和 `give`。双方准备必须互等时拒绝启用，交回尚未就绪的责任方。把仅需在运行期调用的操作留到实际发生时使用。
3. 每项供给按名称列出可用方、操作、操作版本和是否由装配方绑定调用方。使用方用 `提供者.操作` 申请第 1 版，或提交带 `name`、`version` 和 `optional` 的申请。缺可选项不发放入口。缺必要项、版本不符、重复来源、未批准的使用一律退回。模块从 `ports` 取已绑定操作，或通过 `take` 直接调用。需要本人依据时，申请方同时声明 `authorize` 和包含完整操作名的 `proof_for`。提供方限定实际用途。B1、B2、B3 的本人批准由受信方给出当前 `run`、本人 `observer` 与对应任期 `term`。原方每次使用复核范围，重新进入同一对局也须重新签发。
4. [Assembly](assembly.gd) 按准备顺序执行 `begin`、分批 `progress`，按部署顺序执行 `deploy`。E2 建立或恢复事实后，各方 `mount` 自己的对象。随后恢复排期和分片，`ready` 完成相互依赖的连接。进入运行时由入口显式 `collect`。同名的业务方法不会被自动调用。销毁按相反顺序执行，工作凭据及对外用途失效。
5. 通过 `schema` 向 [E2](../world/entry.gd) 声明事实、关系、读写者和来源。通过 `parts` 交本方分片，键为本方编号或带点的子项。各方在 `proof` 给出可核对的记录，在 `check` 指定需要的记录来源，再由 `reconcile` 解释。旧版转换归 `import_prior`。有跨局记录时，`register` 唯一指明交付项目，`seal` 在同一结清点生成记录。不得给 X4 增加逐模块安装、取字段或解释结果的分支。

## 建局、暂停与关闭

X4 在 attach 前确定只读的 `startup_mode`（new、resume、history）。开局结清和候选内部的 running 不授予对外操作权。旧权收回并选定新实例后才发一次 `committed(run)`，由使用方另核运行阶段。暂停候选等待恢复，历史实例不能派发。运行原局存在时同步新建、续玩和重开会返回 `requires_begin`，由同用途分批入口继续。其余可同步场合保持原语义。

[G1、G2 主场景](../client/README.md)只调用按页、按运行绑定的 [Desk](desk.gd)。旧的免确认换局和普通离开已退出。G2 是唯一帧来源。玩家菜单先停表，confirm 交本次目标与损失确认，直接进入分批准备。可信程序同一确认可交 synchronous，调用下列同源入口。有现局缺确认返回 confirmation_required。取消、切换失败和结束提议撤销都留在暂停菜单。启动与手动继续分别核必要能力。

| X4 受信入口 | 状态、结果和限制 |
| --- | --- |
| `open(content, selection)`、`load_slot(path, history)` | 同步新建、续玩或读取终局。内容必须有版本与来源实体。失败保留现局。新场按 E1 关卡独立建世，战役只取已发布父点的部队原件，同局恢复使用原存档的布局和起点 |
| `begin_open`、`begin_load`、`begin_restart(instance)`、`continue_open(id,budget)`、`cancel_open(id)` | 分批准备与取消，票据只在该候选存活时有效。预算影响每次处理量。完整就绪并结清开局工作后才能替换现局 |
| `status()`、`pause()`、`resume()` | 返回对局、运行、分支、实际时点与故障。Godot 帧回调经 X1 采样有效微秒。暂停先推进已流逝时段，恢复重新锚定，不计暂停墙钟时间。必要工作阻塞时保留原因和原进度 |
| `save(path)`、`request_finish(reason)`、`confirm_finish(token)` | 局中只存共同点。D4 根据目标或明确放弃给出结论。正在结清时禁止换局，重复调用沿原分支、原证明和已交项目继续。完成后只读 |
| `restart(instance)`、`leave(instance)` | 必须指向当前运行。重开在准备和切换前核对原实例、原内容和 X2 确认的原起点与时刻。只读历史及无起点的战役拒绝重开。退出撤权和释放，不代替 D4 结算，不改变实体存亡 |

## 时间工作

[Agenda](agenda.gd) 给每方一份工作范围，`bind` 只允许本模块和自己的子项。当前工作标识由运行、用途、独立工作键和代次组成。`plan` 声明时刻、必要资料、连续上界或条件。`result` 查看当前代次，`revise` 对所见代次改期，`earlier` 只提前。取消不撤回已经提交的事实。换局后旧票据不能操作新工作。

`wake` 只接本方同代的条件与来源引用。`await_result` 和 `supply` 支持等待、回执、最早使用时刻和截止时刻。角色授权、计算内容和剩余思考量由原方持有。暂停时不可交付，恢复后按剩余模拟时间给出最早生效点。旧代、重复、无关与晚回分别反馈。恢复只能据本方工作重新取得当前票据。

连续工作由原方报告下一边界。按共同区间收齐后提交，E2 给回执。未确认的提议保留原区间。必要后继先于观察和披露，必要观察者失败时从未完成的一项继续，独立可选观察失败回其发起方。原地无进展阻止越过时点。分批、恢复与技术重领均不追加人物选择。

## 已有业务交接

### 本人决定与持续行动

[C2](../people/entry.gd) 交现任、历史任期和岗位。D1 复用同一任职判断，负责选择和授权。D2 处理实际预留与占用，E3 处理协作、行动、媒体、救援和设备作业。[凭据](credentials.gd) 只决定本次签发是否仍然有效。一个人失能或换任后丧失对应发起权。已提交的发射、已形成的独立后果由原方依据原记录继续。

### 空间与业务入口

[G3](../spatial/entry.gd) 接 G6 的几何查询和 E2 的局部事实，恢复时重建空间索引。E4 分开 C4 的个人估算、D2 的局部条件和 E3 的实际执行。E2 在提交前取 G3 复核。H1 交原始布局，H2 判结构与支撑，H4 判身体，E5 判装备。E1 的关卡来源不能替业务方撤销实体。

## 个人感知的受限入口

B2 按出勤和能力提出观察范围，[E2](../world/observation.gd) 复核本人及有效区间，G3 只接受此范围。B1 交送达、原件和联系段，B2 交辨认，B3 分路领取并按实际采用确认。B3 保管个人经历和材料，C4 仅能取既有包的上下文、个人已知空间、变化、复核和使用反馈。B4 分别采用 B1、B2、B3、D4、D5、E2 的获准版本。玩家视图不能反向写入角色记忆。

## 存档和历史

[X2](../persistence/archive.gd) 使用 [Records.SNAPSHOT](../persistence/records.gd) 写 `company-command/session/4`。局中档和终局档用途分离。先写不可变分片，核齐实际时点、分支、模块版本、可见范围、确认位置、联系版本和在途工作，再发布槽位。临时件核实后替换成功即生效。保存失败保留原槽，`status().checkpoint_fault` 返回具体缺项或存储错误。旧版 `session/2、3` 先核原有依据，再交原方解释，无法还原的历史拒绝接续，不覆盖旧槽。

[战役分支 D3.3](../../openspec/changes/archive/2026-12-24-define-campaign-saves-and-branches/review.md#d33-修复) 现由 [Product](../product.gd) 统一写第 4 版。E1 在 H1 首读前确认本场开局定义。旧地点不再用于发起部队接续。只有旧战役号且本场能独立恢复时，`begin_load` 在切换前返回 `only_this_battle`，同步 `load_slot` 默认返回同名限制，无局时接受限制才以第三个参数 true 重选。有现局仍须以本次 Desk 选择和保存范围确认，限制与损失一次告知，不能用此参数代替换局确认。允许继续本局、再存和正常结算，不能重开为战役、跨场导出或更新原战役册。缺本局必需资料直接拒绝。独立局可从原开局内容重开。

**结清时退出。** `status().publication` 给出 `state`、失败原因、未存损失和上次档案依据。dependencies_readable 只确认原槽身份与 E2 直接依赖可读，其他原方能否恢复仍由正式候选决定。槽已换或无法确认时给 `changed_or_unavailable`。已确认终局给 `published` 和原标识。未发布时可用 `retry_finish()` 续办，未知时只重查。结清时由 Desk 取原始发布结果，只把损失范围和不确定性给玩家。确认后在 X4 内部以 `leave(run, displayed_publication)` 交回同一依据。未知只复查原终局，未发布只刷新原档依赖。实例、终局或可恢复范围变化返回 `publication_changed`，需要重新展示。第三版退出前保留 publication.lookup，重开后可用 `result(lookup)` 查询原键。只交 D4 已发布结果，不开放记录明细或写权。退出不替 D4 结算。

**第 4 版接口，已按 [P8](../../openspec/changes/archive/2026-12-24-define-campaign-saves-and-branches/detailed-design.md#p8-操作格式与接入位置) 共同切换。** `open / begin_open` 以 `kind=new, start` 开新战役，以 `kind=point, campaign, point` 选已发布来源。根点确认不明时只对 `status().candidate` 继续 `continue_open`。此时不能取消、替换、列选、结清原局或退出。普通列表 `saves(offset,count,selected_id)` 只列公开摘要和关系，`load_selected / begin_selected` 传槽和所选记录身份，槽变化重选。终局 `result(key)` 与 `begin_history(key)` 分权。`clear_history(key)` 单独撤销详情并返回实际释放字节及保留原因，结果和后继来源继续可用。

续玩保留对局身份并取得新运行和新分支。历史沿原分支，仅在终局认定后开放 `outcome` 及 `player_history`、`memory_history`、`perception_history`、`communication_history`、`structure_history`、`casualty_history`、`effect_history`。玩家曾经有权看到的内容、实际呈现和事后记录分别读取。局中档不能提升为历史。

## H3 装配

旧册不再为新战斗签发车辆、装备和身体。旧战果按原证查询，旧册缺同点整队编制与逐人处置，不能作为第四版父点。

H3 提交车辆与固定部件，E5 管可拆卸原件。C2 分别登记 unit 与 continuity，H4 登记 people，H3 登记 vehicles，E5 登记 equipment。H1/H2 不登记跨场地点。X2 按同一父点和发布时刻收齐五类登记，缺证拒绝发布。

## 异步原方与有效时段

[实施四第 3 组](../../openspec/changes/define-model-inference-scheduling/detailed-design.md#入站时刻与同刻结清)由 Session 在已提交的运行实例上办理。`ingress()` 先封住该方已入站范围，返回接收运行身份、原有效起点、采样终点、单调截点的操作。该操作先释放封口，只登记自己的实际到达、剩余时间和原票据。X4 不取得业务正文。按正常顺序结清后，只有已追平本次目标且不在暂停、保存、结清或候选准备时，才调用 `caught_up(run,at,sample)`。实际提交设备前仍由原方核令。后端故障按实际发生的有效点交付，不能让普通工作失败阻塞世界。

## 存取证明按用途交付

[装配](assembly.gd) · [重收与切换](session.gd) · [原件与比对](../persistence/archive.gd) · [分段预约](agenda.gd)

- 原方在 projections 逐用途声明 to、version、fields。接收方的 check 逐项给出相同的 source、use、version 和 fields。有受限选择器的用途还须声明 request，原方核准完整引用集合。缺失、重名、字段不符或使用整份入口领取新增范围均拒绝。未改变的来源继续按原声明交付。B1 给 B3 的 streams、给 B4 的 reports 与 coverage、给 X3 的 device 分开。B3 分开交 briefing 与 processing。完整公开证明只随同点交 X2。
- X2 仍从 Archive.admit、decode 处理用途及原件，Session 重收后交 Archive.compare。原版模块清单与现行完全一致时沿用原证。Product.PREDECESSORS 列出批准的前序组合，原方在 upgrade 声明 prior，0 表示原先缺席。只交变化方本人全部分片，返回 fragments 和 proof。新方先排除既有工作和预约。其余版本保持原有约束。旧清单无权自报空开局。无清单时的开局例外仅由 B4 导入原方确认，其他方的恢复核对仍须成立。旧证明确为空的分片由来源交 empty_evidence，接收方用 empty_from 声明，实际有原片或既有工作时拒绝。
- [实施三](../../openspec/changes/archive/2026-12-24-define-campaign-saves-and-branches/impact.md) 继续在这些入口承接战役选点、发布和其他版本变更。不可变原件、旧档与原局在候选失败时保留。受限输入留在原方分片，不能通过玩家视角领取。

X2 对本次导入签发的来源只经 Session 和 Assembly 交相应原方。B4 的空开局与 X3 的前序缺席分别核准，不接收存档自报的许可。终局和暂停再次存档保留原工作的运行来源，续玩采用新分支，历史只读原分支。

## X3 共同登记

[产品清单](../product.gd)的 [X3](../inference/entry.gd) 在 G6、B1、B3 后准备。每次实际切换只发布一次 committed。D2.assign 的后继由 X3.results 承接，[D4.goals](../command/objectives_entry.gd) 改在其后，B4.display 仍在目标结算后。X3 不提供角色意图或目标结论。战役的来源确认和根点发布由实施三 S1 在原提交位置扩展。

**P8 分支时基。** 初始根按原起时，后继场由 E1 读取 modules.E1.interval_us，明确非负整数模拟微秒。X2 确认来源和时基后交分组，重开与同局恢复不重加间隔。H1 按本关建世。


### U1 结束指挥

关卡的 `modules.D4.extraction` 必须提供 version 1、side 和 zones（区域名到有体积的世界坐标 AABB）。control 是接管所需的公开目标 ID 数组，空数组要求撤离。没有必要目标须显式 free。目标默认 required，依赖的任务不可保密，必要及接管条件只接受 always 或 deadline，不能撤回。战役须明示 `modules.E1.campaign.final`。独立局直接收官。概率由 G6 定版，关卡不能传随机种子。

Battle.request_finish 传 rules 或 abandon。返回可披露的目标、报告、区域、警告及一次 token。选定原因不可用时返回 options，不代选放弃。取消用 cancel_finish(token)，保持暂停，玩家主动继续才恢复计时。确认用 confirm_finish(token)，失败只按原选择 retry_finish()。改选、恢复运行、换实例均不可重用旧 token。成功前不开放新历史结果。此入口完成与跨战役原件切换分别记录。


**建队和部署。** `modules.E1.formation.id` 指向 `modules.G6.formations`。编制声明 side、units、members 与 posts，成员有稳定身份、所属单位和可选姓名。岗位给出合法候选人。E1 的 sides 以人员号指定阵营，required 列必需岗位，replacements 只从模板补员来源取人，rear 按后方接收岗位列可接收车号。C2 的 appointments 绑定本场实体，不能把稳定人员号当成本场任命。H3 的 fleet 明示各车阵营。E5 的 originals 列本队登记实物。局内实体号、座位和操作授权不跨战斗。

**结果与履历。** `Battle.result(key)` 交本场人员处置和上场失踪人员消息。首次失踪不披露最终去向。原战报保留当时结论。独立局和战役末场直接揭示。取得已发布结果后，`Battle.personnel(key)` 查该支名册，`Battle.personnel(key, person)` 按稳定身份查获准任期与记录。独立局仅有本场条目。回放详情清理与结果读权分离。原件不完整、分支不符或本次发布尚未确认时不可查，不转读另一分支。

### 抵达与撤出目标的先后

普通区域目标沿用原有区域规则。完成撤离的条件写为 `kind=extracted`、`subject=世界实体号`，可选 `zone` 限定本方撤离区。撤出只认一次，不能设置正持续时间或要求持续成立。直接事实目标没有签收条件。引用任务时由 D5 记录本人签收、终止时所在的 E2 序号，只有要求签收的任务才依赖签收。

D3 从 [E2 原件](../world/README.md#交接事件)取得同一事件前后的状态，把同任务版本的交接前值和终值给 D4。D4 先锁一次性或已到期的成绩，其余持续条件才取终值。D5 只接任务终值，B4 只消费最终获准的公开修订。保存和恢复时，D5.assessment_proof 仅在共同取证时向 D3 提供任务资格及最终结果，D3.outcome_proof 限 D4 核指定版本的结论。缺少原件、消费序或签收时序时拒绝该存档或结清。[实际离场](../world/README.md#u1-实际离场)只认 E2 整组原件。终局仍在区内的存活者免抽归队，不追授离场目标或车辆回收。

## U1 第四版联合交接

Battle 由 Product.WRITE_VERSION 4 统一装配。原场选点、开局、结果、档案及获准历史沿 Battle 公开入口。失踪首次封存，直属后继结清揭示，不向同场视角开放。撤销详情仍可凭已发布点取人员档案。旧册不发第四版资格。

[双方用途、失败和恢复边界](../../模块概要设计/跨模块交接.md#单场战斗与部队延续)
