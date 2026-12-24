# 独立审阅与决定

> **U1 正式版规则调整 · 提案待讨论。** [单场战斗与部队延续](../2026-12-24-define-battle-extraction-and-unit-continuity/proposal.md) 取代下文所有与持续地点、战场跨局演进、旧座位继承及按结局名单发资格有关的旧约定。原版说明仅作既有行为与迁移依据。同局保存和历史权限不变。

此前签署限未变范围。下列旧状态不能放行 U1，设计审阅、处置和用户决定见[共同审阅](../2026-12-24-define-battle-extraction-and-unit-continuity/review.md)。

## 审阅范围与结论

仅审阅 H5 正式版设计。以下版本以 [详细设计](detailed-design.md) 的修订及[处置表](#发现及处置)区分。代码基线为 main@501976c。未提交内容为本变更七类材料、项目交接、模块概要和跨模块交接中的 H5 条目。其他会话正在修改同一工作区，其未交付的设计按依赖对待。下表均为主会话收到独立只读 Agent 的意见后记录。审阅人不参与编写本案。

| 阶段及组号 | 设计修订、代码基线与未提交范围 | 独立审阅者与来源 | 已读范围及未覆盖项 | 结论与阻塞编号 |
| --- | --- | --- | --- | --- |
| 设计，1–3、5–6 组 | 第一稿，同上 | h5_structure，结构方向 | E2、G3、H2、H3，追到局部响应、接续、存取。未评人物策略 | 阻塞 R01、03–07、10、12 |
| 设计，1–2、4–6 组 | 第一稿，同上 | h5_personnel，人员装备方向 | 实际操作、E5、H4、感知、跨路径受理与跨场结果。未评车内几何算法 | 阻塞 R01–02、07–10、12 |
| 设计，跨 1–7 组 | 第一稿，同上 | h5_runtime，运行方向 | 启动、调度、授权、联合结果、恢复和终局。未评局部材料参数 | 阻塞 R01–04、07–08、10–12 |
| 设计复阅 | 第二稿，以上修改及关联用途 | h5_structure | P03–06、P09、P11 | 原问题解除。有限来源在确认前如何取得需求仍缺 R13 |
| 设计复阅 | 第二稿，同上 | h5_personnel | P02、P03c、P07–11 | 原问题已承接。R13、14 仍阻塞，R16 为新增移动流的条件性遗漏 |
| 设计复阅 | 第二稿，同上 | h5_runtime | P01–04、P08d、P09–11 | 原问题已承接。仍有 R14、15、17 |
| 设计复阅 | 第三稿，以下限于修订及影响范围 | h5_structure | P09a、HP6、WP3、VP2 及第 5 组交接 | R13 已解除，需求、批准和净耗各有采用方 |
| 设计复阅 | 第三稿，修订及其采用者 | h5_personnel | P08d、P09a、P10a 和 P11 的移动感受及对应条款任务 | R13、14、16 已解除。费用分开、同舱实配与未结感受恢复均有采用依据 |
| 设计复阅 | 第三稿，修订及其采用者 | h5_runtime | P03、P08d、P11 的 B4 核对和对应条款任务 | R14、15、17 已解除。实际持有先于占用，最终回执和原接收方同步切换 |

**结论**　第三稿按本次假设通过独立设计审阅，已知设计阻塞均已关闭。三项规则随后按第三稿获用户确认。未评估实际运行、其他会话尚未完成的供给、内容参数或模型表现。

## 发现及处置

以下均已采纳为设计修改。路径相对 [game/](../../../../game)，具体行和替换范围见[影响分析](impact.md#补充影响与原方处置)。现有实现中的缺口与新增用途才会触发的风险分开列示。解除指设计有明确负责方、可执行的交接和对应任务，未表示代码已经改好。

| 编号、类别与来源 | 条款和实际路径 | 触发条件、后果与证据 | 负责方、阻塞范围 | 处理依据、任务和复阅结果 |
| --- | --- | --- | --- | --- |
| R01 现有声明过宽 | P01–04 · world/portions、equipment/equipment | 直接接现有权限可绕过实测或任查原件 | E2、E5，组 1–2 | 撤 H5 的旧提交与全件查询，限本次证明。1.7、1.16–17、2.10–14。二稿解除 |
| R02 原方偏差 | FP1、EQP3 · equipment/workshop、world/publication | 移动时从旧点发出，步骤剔除或扣量失败后可能单边生效 | E3、E5、E2，组 1 | 最终宿主与姿态、耗用、有效贡献共同确定。1.6–8、1.11–16。二稿解除 |
| R03 新接入缺口 | P03 · action/entry、runtime/agenda、world/publication | 摘票后丢运动依据，终点变化时旧空段不能证明未接触 | E3、G3、E2、H5，组 2 | 摘票前取所有合法前缀，已达后按最终位置重核。2.1–8、2.17–19。二稿解决复核次序，原键取件见 R15 |
| R04 既有单根限制 | WP2、WP4 · world/portions、world/publication | 两个独立来源相遇，子槽标签不唯一，联合分配定位会错 | E2，组 2–3 | 独立相遇事实逐项绑定父代次、完整子槽和局部名。2.10–14、2.20、3.16。二稿解除 |
| R05 新用途与原行为冲突 | BP1 · structures/fracture | 旧区域作用直接耗散，轮廓内没材料也可能吞掉方向段 | H2、E2，组 3 | 实际交材后再认吸收，未触材保留原量和排除范围。3.1–5、3.14。二稿解除 |
| R06 既有 R6 交接不全 | VP1 · vehicles/service、spatial/vehicle_contact | 入车时忘记刚处理的突出部位，出口缺父引用及运动条件 | H3、G3、E2、H5，组 3 | 按同一连续范围排除，只从实际出口续上。3.6–17。二稿解除 |
| R07 既有 W15、H4.11 偏差 | P07、P09b · equipment/exposure、health/service、world/portions、vehicles/service | 只认上一层，直接与穿戴分开花费同件保护，先提交者影响结果 | E2、H3、H4、E5、H5，组 2–4 | 每层保留已处理的实际交集，关联需求收齐后一次裁定、分别登记。2.16、2.20–22、3.18、4.20–28。二稿解除 |
| R08 新接入缺资格 | FP2、EQP2 · action/equipment_work | 普通启用步骤已释放，E5 不能替 E3 申领 D1、D2 权利 | E3、E5，组 4 | 持续办理区分手部、设备与用途。4.16–19。二稿解决原权属，先后与收费见 R14 |
| R09 新用途缺输入 | P03c、P10a · equipment/instruments、spatial/queries、world/stimulus_contacts | 全知相交不能替代有误差的观察，晚交或重复交会影响注意 | E5、G3、E2、B2，组 4–5 | 按实际测量窗口交限定读数，按已达流在观察前交。4.9–15、5.18–21。二稿解决来源，取源见 R16 |
| R10 新增来源与原判断冲突 | P09a · vehicles/environment、health/entry、equipment/entry | 暴露分母不一可能放大影响，原非 H3 归 H2 的路径会混源 | H3、H4、E5、G3、E2，组 5–6 | 互斥分区，外部强度、舱内存量和其他压力分别核。5.4–9、5.13–17、6.18–23。二稿解除，有限来源见 R13 |
| R11 既有整份核对与新用途冲突 | P11 · runtime/assembly、world/entry | 跨用途泄露，旧档缺所有者时不能猜空，终止后仍须能追溯 | X4、X2 与各原方，组 6 | 依 A2、S4、S9，各自迁移和定向取证。6.1–17、6.30–31。二稿解决原义，原接收方见 R17 |
| R12 规则调整 | P11 · vehicles/service、runtime/session、people/body_register、equipment/continuity | 未来车内段阻止终局，全部清除又会抹去已成后果 | H3、H4、H2、E2、E5、H5，组 6 | 按 Q3 A 只截止终局副本，保留当前必结、已成伤情和舱内量。6.24–29。二稿设计解除，用户确认 A。此编号仅指本表 |
| R13 二稿遗漏 | P09a · vehicles/environment、world/projections | 只有事后受理证明，无法在分配前取得各口需求 | H3、H5、E2，组 5 | 先按同舱余量限需求，再按来源逐口批，最后同组核净耗。5.15–16、5.22–23。三稿解除 |
| R14 二稿与实施1 v5.1 有出入 | P08d · U03、U07、U11 | 裁前直接占用会抢占额度，一次释放费用也无法覆盖反复测量 | E3、E5，组 4 | U03 只读，D2 裁得后 U11 办理。每次实测与释放分别结算。4.16–19、4.29。三稿解除 |
| R15 二稿采用遗漏 | P03 · action/entry、runtime/agenda | 只有路径没有代次，无组票仍取初始计划结果 | E3、H5、E2，组 2 | curves v2 先交代次，after_physics 保留，按原键取最终结果。2.23–25。三稿解除 |
| R16 条件性遗漏 | P10a · world/world、perception/senses、perception/service | 若仍取固定端点，移动征象的射线、强度和未结感受在恢复时可能失真 | E2、G3、B2，组 5–6 | 经同一历史截面取源和重开，按原进度恢复。5.24–25、6.34–35。三稿解除 |
| R17 二稿原采用者遗漏 | P11 · world/entry、visibility/entry | 新证明进入原 E2 整包会泄露或导致用途不匹配 | E2、B4，组 6 | 只对原 motion 同步切换签发与采用，保留原比对。6.32–33。三稿解除 |

## 用户决定与交接

- 已确认的[模块划分 R12](../../../../模块概要设计/模块概要设计.md#h5-投射物与作用传递)、角色权限、真实时间与信息隔离继续有效。用户确认 [Q1–3](proposal.md#请一起决定的三个场面) 依次为 B、B、A，沿用已审第三稿。取舍变化只重开对应条款、采用者及关联审阅。
- [实施1](../2026-12-22-define-continuous-actions/detailed-design.md)保留通用授权、资源及持续步骤，[实施三 X2](../2026-12-24-define-campaign-saves-and-branches/detailed-design.md)保留共同清单、分支与原证，[实施四 X3](../../define-model-inference-scheduling/首发组合与并行开发.md)保留模型用途及 X4 A2。H3 保持未归档，五个原事项仍由原变更接续。共同文件按[双向交接](../../../../模块概要设计/跨模块交接.md#投射物与作用传递)分用途认领。
- 提案阶段到此结束。用户授权按组 Apply，每个开发组独立只读审阅，不做测试。并行会话若变更本案依赖的公开语义，应先按受影响范围更新设计及审阅。

## 正式实施 · 第 1 组 · 发出与领用

基线 main@501976c 及同工作区实施1 的 U03、U07、U09、U11。工作区版本 G1.1 → G1.2。单组回退边界包括 E1、G6 内容入口和冻结，E3 作业中的发出段与逐人许可字段，H3 工位取用，E5 service 步骤与返证，E2 发行、限权、发布和 H5 领取。保留同文件的并行授权、D2 和结算变更，不能整文件撤回。X4 产品登记仍归第七组。

| 任务 | 代码及实际采用依据 |
|---|---|
| 1.1–3、1.12 | scenario/entry 提供 opening.propagation。resources/entry 调 propagation_catalog.freeze 与 coverage，按用途裁内容，核事业方、几何类别、材料与响应。 |
| 1.4–5、1.10 | projectiles/entry 自行装配；traffic.install 注册领取，distribute 以 E2 连续发布水位、E5.release_proof 及同槽可用量建立唯一在途起点。未登记产品，不对外开放。 |
| 1.6、1.11、1.13–14 | action/consent._accepts、equipment_work._method、_release_step 采用本人授权、工位和真实持有。vehicles/intervention.station_use 查实际装置。equipment/workshop 在 step_basis 和 perform 采用实际功能及共同投入，装备原件记录 projectile_output。 |
| 1.7–9、1.15–17 | world/publication 在分组占用前由 releases.authorize 核资格，seal 在共同裁决后按有效宿主变换签发。world.confirmed_release 只给原槽，projections.Evidence → equipment/entry.release_proof → gear.release_proof。workshop.acknowledge 只收真实出口。world/entry 限定 flight 和 portions v2，历史来源进展沿独立资格，后续分配在第二组。 |

独立审阅 g1_review 初审按现用链路只读。原提交遗漏的射向与坐标系改签、工位资源、另件耗能、发出资格及目录交叉核对分别由 D1、E3/E5、E5、E2/G6 收回。E2 原 release 与 E3 下落通知同名，改用 E5 专用记录并在占用前拒绝错误组。原发出凭据仅从已成效果的 releases 精确取用，余额不能代替。并行 U09 提取 _physical_items 后引用了不在作用域内的 index，按本次作业 job.index 取用。

G1.2–G1.4 限定复阅仍由 g1_review 独立只读完成。G1.2 关闭原授权、资源申请、另件耗能、下落、发出资格、原槽和共用入口问题。G1.3 将本步主辅装置与材料按实物合并，报价与实付共用 _operation，操作者专用资源不再施加给全队，两项关闭。G1.4 将各方法的 step.geometry 和初始形状交同一占形解析，逐可损部件核类别，保留始终无独立占形的库存。最后一项关闭。第 1 组限上述范围通过。此结论不覆盖后组的运动、局部响应、切片迁移、产品登记或整体交付。


## G2.1 · 分组审阅与 P04c 退回

main@501976c 共享工作区，独立只读 g2_partition 覆盖 2.9–16、20–22，g2_motion 覆盖 P03。首轮未通过。分区、分度、同刻后继、即时授权、层齐、运动覆盖和缺证续领按原约修复。更正的首笔与未成版号缺生产方，暂停 2.13–14，原变更新增 2.26–27，补充 P04c。第一组已审的普通发出仍有效，新增关联随第二组独立审阅。

### G2.2 · P04c 限定设计复阅

独立只读 g2_design，main@501976c 加共享工作区，2.13–14、26–27。初读发现跨行动承接实物进度缺前笔、已结记录不随 H5 片恢复两处遗漏。按 E3._step_input 已交身份，明确跨修订独立办理，恢复只取 A2 flight_match，开放后才经 available 取限定原槽与代次。统一 P04c、EQP3、WP4 与交接。限定设计复阅无阻塞。恢复受影响实施，分组与整体未通过。

### G2.3–G2.5 · 501976c 加共享区，分组复阅

- g2_design 独立只读复审 2.13–14、26–27。首版 E5 先筛行动再取最近步骤，会让换手后的旧任务误用前一周期。已按原件、方法、步骤取最近，再认行动与修订。开局继承按第一份原件进度认定。限定复阅通过。equipment_catalog 的 supplements 与 E3._step_input、workshop.acknowledge、releases.earlier 共同确定前笔。portions.available、_amendment、_published 核原关联。flight_span.certify、traffic.prepare / resolve_span、flight_round.resolve 在同票核前后版。
- g2_motion 独立只读复阅 2.1–8、17–19、23–25。structures/destruction 与 physical_cut 区分空域，E3.curves v2 与 E2.flight_basis、publication._reached、flight_span.resolve 分开预测、已达段和换姿后的末端占形。穿戴原件和非物理部件按真实用途处理。修订向外离开、同微秒多面、末端重新包入、薄面横穿及短段裁切。Motion 从锚点求段，按截止换段，保留下一有效读数。traffic._received、settled 与 flight_round.result、ack 按票续领。G2.5 已关闭剩余运动阻塞。真实支持测量和付费由 4.7–10、21 承接。
- g2_partition 独立只读复阅 2.9–12、15–16、20–22。flight_span._front 给离散互斥区域，traffic._partition 与 motion.split 承接，inside 跨即时后继延续。portions._balanced 以原方整分度结清。flight_round 只交即时组引用，由 world.publish 回到 E2 持有的原组和实收确认。portions 的父代次、完整槽映射、progress、_published 同查联合效果。layer_ready、车辆 _collect、_successors、_retire 和 H5.collect_due 按当点原槽释放后继，H4/E5 保留被阻时点。最后修订无接触延迟子项实际预约后同点补领。

G2.5 g2_partition 独立复阅已解除最后的无进展阻塞。第 2 组按上述版本通过。回退单元为本组运动签证与共同分配、E5 与 G6 补记、H3 旧槽合批和两侧待办保留，须一起切换。第 3 组 3.18 已有前置接线，尚须与车内外完整路径共同审阅。产品登记尚未开放。

## 正式实施 · 第 3 组 · 材料与车辆

基线 501976c 加共享工作区。G3.1 独立只读审阅按 P05 和 P06 两条交接分工。交叉项 3.15 同时追至部位与已过区间。以下均为本轮新增路径及直接影响。

- g3_vehicle（3.6–13、15–18），G3.1–3.3。已采纳六项。E2.portions 按原投递和实际受托车区分贡献主体，恢复同口径。measure 统一整分度，G3.vehicle_contact 交实际已达面，后段由 H3.contact 办 transit。G3 给舱界，H5 不在空边界分叉。E2 沿原委托回交 lifetime 与 hard，traffic._outside 扣实际路程，恢复外部运动并清除旧材料尾段。设备占形及末端改挂均带生效代次。_continuous 仅继承本面与 G3 确认仍连续的先前范围。原件离场、车内外突出部位及原 H2 撞击签收均已追至消费者。service._successors 与首次 _collect 使用同层前提。G3.3 车辆限定复阅通过。
- g3_material（3.1–5、14、15），G3.1–3.2。已采纳锚点、同点后层、无实触分叉、区域投入、逐项受限结果、预演换形、空段、递归槽号和即时批次拒绝问题。G6.deposit、G3.flight_span、H5.traffic、E2.flight_round、portions、publication 及 H2.fracture、destruction 共同切换。G3.2 确认其余处置，留下运动尾段与切向加速的半开面。G3.3 改为 G3 留原时刻的运动截面并按剩余区间裁切，同步按局部相对法向判断。

G3.3 g3_material 对剩余两项限定复阅通过，依据 flight_span.resolve、_slice、_first 与 Motion.span。第 3 组按上述工作区版本通过。共同回退范围为材料、车辆的受限交接，含 G6 分型、局部运动截面、E5 安装版次和 E2 签发。第 4 组的防护、引导和第 6 组的跨方存取尚未完成。

### G4a.2 直接件、穿戴、人体与出口（501976c 上的工作区）

两位只读 Agent 分别复阅实际读写链。g4_wear 首轮发现分度与有效能力不符、联合受理越权、缺回执重复判伤和部位刺激混并。E5 wear、exposure、equipment 统一原需求及有效储备，E2 内部合并独立提交，H4 按原键取件，部位分开。g4_residual 首轮发现出口位置、事发截面及连续层凭据失真。G3 以中心继续原尾段，E2 以真实交付签名核对出口和穿戴连续层，H5 取得新槽再消待领。两人分别复阅 4.3–5、4.24–28 和 4.1–2、4.6、4.23，原阻塞均关闭。相遇续槽的历史离面问题归 4.14。未覆盖后续存取、产品登记和其余第四组。

### G4b.5 相遇 4.13–15（501976c 上的工作区）

只读 g4_meeting 依次复阅 1–5。首轮指出首触时间误差、同点新发和后继段丢失、相遇分度与补项二次更正。G3 按统一原扫掠时基留待领段和首触时间下界，H5 据整分度逐对计算、E2 核双方并清除更正资格及已离开连续层。二至四轮发现的旧票互斥、代次、排序及信息泄露已改为唯一持有、原代次、原事发稳定摘要。第五轮关闭零半径直线比例精度问题。未评测量、跨档与登记。

### G4c.5 持续授权与分项支付（501976c 工作区）

独立只读 g4_authority 审阅 4.16–19、4.29 及其交叉。首两轮收紧了保护目标的本人所知，既有 D2 持有保留在原人，启用后释放移动与手部，续持仍经同批额度裁决。E5 分别确认设备库存、冷却和其他失效条件，已用授权累计到同一修订，启用代次独立。E2.defense_paid 对本次操作、实物、金额和效果逐项核对，缺回执沿原键重领。后三轮修正读数提前报价、已发动作被恢复重放、末槽与保护期限、保留字。E3 交最早截止，E5 在报价前核对可用期。仅以上工序复阅关闭，测量及支持窗口另审。

### G4c 交叉退回 P06d（501976c 工作区）

g4_sensors 对 4.8 与 P06c 的实际交叉发现入车后只看窗口会错误续证。暂停该部分，连带重开 3.10–13。g4_interior 只读复阅第一稿提出同源分流后原件被复制、同点已付读数落在旧窗之后两个阻塞。第二稿从首个原分配计入所有剩余去向，同点只采用此前已付且当时可用的结果。复阅通过，允许继续实施。此结论不覆盖实现。

### G4c.8 测量与授权（501976c 工作区）

g4_sensors 独立只读复阅关闭 4.9–12、4.20–21。处理了可用延迟、读数队列、相对运动、交会与感知隔离、空读数的支付及重领。E5 用当前实际费用判定可测量性，待命耗电与磨损按待命资格结算，发射仍须另行取得完整资格。未包含 P06d 新增的车内条件、出口及同刻生效查询，另交独立审阅。

### G4d.4 车内接续与信号（501976c 工作区）

g4_interior 独立只读复阅 P06d 的 3.10–13、4.7、4.8 和 4.22。首轮三处阻塞均由原方处理。E2 的 portions.materialize 只计 H2 实际出口，更新同一份受领材料。E5 的 defense.window 向 E3.defense_step 复核原持有及有效期，结合设备状态和此前已付读数交下一界。H5 的 Motion.steer 到真正可用时才采用信号。二轮确认关闭。

另采纳分流后被跟踪身份的遗漏。E2._mark_fragment 沿真实去向签匿名信号，单向续段沿用。G3 的 vehicle_contact.trace 固定同距顺序。三、四轮闭合。H3 的 service._collect 复核在途时限，applied 仅撤回已确认的输入。H5 的 traffic._conditions 与 _outside 采用原槽条件和实际出口，跳过车内测量。按本次工作区记录，未覆盖第六组存取、第七组装配和第四组跨项结论。

### G4.4 跨项静态审阅

独立只读 g4_whole 以 main@501976c 和本次未提交的工作区为依据，覆盖授权、持有、测量、分项结清、原件、首次实际发出、相遇和共同受理，以及前 3 组直接交叉。G4d.4 覆盖车内的分支与反馈。本轮查出三处问题，按同一范围复阅已关闭。

| 交叉问题 | 处置与源码依据 |
| --- | --- |
| 读数排队时可能先后取得不同目标 | [Motion._addresses](../../../../game/projectiles/motion.gd) 在真正采用和判断终止时复用。其他目标的读数不改变原关系，也不能凭它推断原目标消失。 |
| 装置已确认丢失且无其他用途，仍会继续支付 | [E5._readings、window、order](../../../../game/equipment/defense.gd) 保存实际付过的丢失结论，移除失去用途的绑定。继续投入须有仍有效的用途。 |
| 防护的首次无效时刻与上级授权的最后有效时刻被混用 | [E3._watch_end](../../../../game/action/equipment_work.gd) 在本方换算。E5 不接受恰好到自身截止时的新释放。有效设备在原读数到期时取得的同刻新读数可以接续，不能越过本人授权或设备寿命。 |

**分组边界。** 依次保留前面 G4a、相遇、设备授权、感知和 G4d 的作用域。在同一未提交范围内还包括 [G3 车内接触](../../../../game/spatial/vehicle_contact.gd) 同距排序、E2 的分流和接收端依据、[H3 受托过程](../../../../game/vehicles/service.gd)、[H5 实际出口](../../../../game/projectiles/traffic.gd) 和各入口说明。与实施1 共享文件只涉及防护用途及实际发出，与其余授权、个人信息、跨场及研究文件无共同回退授权。未创建 Git 提交。

上述结论限当前建议方案的代码及交接。车内搜索规则的产品确认与静态审阅分开，未确认前保留 4.22，不宣布本组完成。第 5–7 组与整体交付未审。

### 第四组收尾与 4.22

用户确认 P06d 第一种方案。与 g4_interior 的 G4d.4 和 g4_whole 的 G4.4 所审版本一致。实际入口为 [Traffic._cabin、_outside 和 _guidance](../../../../game/projectiles/traffic.gd)、[Motion.steer](../../../../game/projectiles/motion.gd)、[E2.observe](../../../../game/world/flight_round.gd) 与 [E5.window](../../../../game/equipment/defense.gd)。车内不安排自带探测，出口跳过本点及更早的采样点，只有实际测量才扣预算。既有信号和失效沿原时间处理。此前保留的用户决定已补齐，第四组关闭。

续做时 Git 基线为 28336f3。实施1 的持续行动已入主规格，上次审阅以同一套持续行动工作区为前提。本次只同步该选择，沿用已适用的两个独立结论。第五组起另列源码范围。

## G5a · P10a.4 移动征象及实际相遇

独立只读 p10a_motion 与 p10a_perception，分组版本 P10a.1–4，最初为 28336f3，复阅对应 bd61c45 与当前工作区 H5 分项。实施1 的 R1 与 R2 已在期间提交。保留其 B2 自行绑定 heard 与 surface，后续 R6 认领旧观察读口及介质授权。本分项回退范围为 H5 的 motion、traffic，G6 的 propagation_catalog 信号，E2 的 flight_round、portions 相遇、publication、chronicle、stimulus_contacts、world、observation、projections 的 Observer 入参及受限结果、reader、sensory_view、disclosure 与 entry，G3 的 signal_path、flight_span、observation，B2 的观察入口、senses、attention、delivery 和 service 的同窗进度。不包含其他会话对同一文件的独立变更，无 Git 提交。

- 5.18–20、5.24–25 的本人位置、暂停与未成运动问题属本组遗漏。B2.observers.ranges 沿有效出勤交半径与眼位，G3 在可能运动与实达曲线两处报界，E2 只准已领原片、本人和截面。flight_round._passage 在同轮发布实际曲线。相遇真实消耗按最后一笔耗尽时刻裁断，瞬时作用在联合分配内交。光按眼位，交个人时再变回身体坐标。disclosure 用射线的原截面，还原相遇使用原提交。原事件内的曲线不再由 Observer.entry 交 B2。
- 5.21 按原流和连续起点保持注意进度。senses._exposure 将同一静态发声与同流经过各自归一，只在真实条件变化及原窗口重取样。连续穿过视锥或静态区域不因无关提交打开新窗口。连续未变表面合并。delivery 合并的强刺激用私有经历键去重。service._resolve 在整窗成立后才提交已计时间。p10a_motion 于第 3 轮、p10a_perception 于第 4 轮关闭各自阻塞。
- 结论只覆盖这六项和相遇瞬时。5.10–12 还包含区域作用，保留未勾选。P11 版本切换、B2 未结联系与进度核对、全组和产品登记均未审结。

## P09c.2 规则补充及影响设计

用户已明确按实际外部停止点释放一次。独立只读 p09c_design，以 bd61c45 及在途改动复阅。初稿未区分车表与实舱、材料实际受理位置与候选末端，也缺少 E2 从 G6 获准可核的场源权限和两端在烟外的透射路径。现分别落在 BP1、VP2、GP1、PC1、WP3、PP1、P01a 及 5.26–30。P09a 明确先结原有流转和固定件，再从同舱余量核外部接纳。原件停止证明随提交保留，不能扣住原答复等待空层。设计复阅已通过。实施和 P11 各自另计。

### G5b.4 · P09c 外停判据和完整主支

基线 main@bd61c45 加工作区本组。独立只读 field_stop_review 从已付发出追到场段，surface_review 从 H2、H3 实际吸收反追到 E2。初审发现按交车首槽签外停会漏掉包围盒到真实外层间的空程，单面受理位置也不该取弹心。G5b.2 沿运动申报实舱进入点、保留外缘和实际外停时刻，先取得结果再撤委托。G5b.3 将外部发生的分裂和单受体回执区分。G5b.4 补齐未入实舱且尚有单支退回、外层未耗尽后的延续。两位复阅确认原项关闭。

5.26–28 见 game/world/portions.gd 的 _lot、_issues、compose、progress、field_stop、_material_result，game/spatial/vehicle_contact.gd 的 _segment、trace，game/vehicles/contact.gd 的 divide，game/structures/fracture.gd 的实际消耗，game/spatial/flight_span.gd 的 spent_point，game/world/flight_round.gd 的 resolve 及 game/projectiles/traffic.gd 的 _outside。game/projectiles/exterior_fields.gd 与 game/world/field_ledger.gd 按原发行槽提交并取真实场段。范围限外停。外场持续暴露、R6 消费、同点恢复和产品登记另记。


### G5b.7 · 外场时刻和 G3 光程供给

独立只读 optics_review，仍为 main@bd61c45 加工作区。G5b.5 统一 G6 外储量和舱容量整分度，按历史实材截去实舱与被阻挡的烟层；G5b.6 收入不可损地形、资源及目录物理形状；G5b.7 让双面三角面只取第一次截线，避免在零厚度面二次舍入。各轮复阅已关闭所报问题。5.3 的场阶段以 game/projectiles/exterior_fields.gd、game/world/field_ledger.gd 和 X4 必要工作入口为据，5.13、5.29 见 game/resources/vehicle_catalog.gd、propagation_catalog.gd 和 E2.mount。5.30 的 G3、E2 原方见 game/spatial/field_geometry.gd、G3.field_light 和 E2 内部 fields.optics、changed，R6 6.23、6.26 尚未采用，整条不勾。持续分区、实际舱内扣增、P11 及注册不在本次结论中。


### G5c.5 · 外场直接受领与共同分区 / G5d.3 · 入舱设计

main@bd61c45 加本工作区，阶段内独立只读。G5c 代码回退范围为 G3 的 field_survey、exposure_partition、vehicle_contact、flight_span、entry，E2 的 field_ledger、publication、projections，H5 的 exterior_fields 和 entry、H4 的 service/body、E5 的 instruments/exposure、G6 对应内容约束。保留前组 P09c 的外停和消光。

- direct_field_review 在 G5c.1–3 追到 E2 在同次发布办理签收，指出 pressure 与外场介质混计、部位减免后的真实刺激及同刻失去防护与解除的冲突。G6 冻结介质及响应，H4 保留原量、先结旧段再复核，E5 机械仪器单取压力。H5 在受领前分发变段和解除，在实停回执后开新场重新分发。G5c.3 复阅原阻塞关闭，覆盖 5.7–8、5.17。
- coverage_review 在 G5c.1–5 指出无通用形状原件、跨车重叠、落选运动的缺口。取真实受领区域，统一八点分区、全车舱界和候选曲线，G3 将预测曲线与起止绑定到静态限定调用，E2 在正式发布前交实际曲线。G5c.5 复阅关闭本处阻塞，覆盖 5.14 和 5.1 直接段。未审材料与开口，不据此勾总体 5.1。
- p09d_design 在 G5d.1–3 审阅用户选择的 P09d。原 P09a 未给无总额来源批准路径，已统一同口同舱限量、全部来源逐口批准、仅限量来源扣额。同步用途表、HP6、VP2、WP3、5.16 与跨模块交接。G5d.3 限定设计复阅通过，实施另审。

### G5d.8 · P09a、P09d 局内共同入舱

基线 main@bd61c45 加工作区。5.6、5.15–16、5.22–23、5.31 局内实现按同一边界回退。包括 game/resources 的两份目录、G3 field_survey 与 exposure_partition、H3 entry/service/environment/intake、E2 entry/portions/field_exchange/field_ledger 和 H5 exterior_fields。P09c 的场源与 G5c 的既有直接暴露保留。

- coverage_review 的 G5d.4–5 从真实入口判到外侧、转向和跨车舱界。修正向内或穿舱接点仍能接纳的问题。已关闭。
- intake_volumes 的 G5d.4–6 追到同舱多口早满、浮点末分度、旧提交序号改变并列。共享连续速率报界，整份按 Measure 判，原发出的 incident 摘要与车口身份定序。已关闭。
- intake_commit 的 G5d.4–8 确认同刻等待 H3 原存量、G3/G6 独立约束、旧新阶段分证、共源共车分别组装及回执。已成未取沿原截面重领，无关组准备错误单独处理。G5d.7 遗漏的旧局部引用随同清除。独立复阅均已关闭。

本处仅审入舱及保留舱内已成量，未判定 H2、B2 的 R6、P11 和正式登记完成。

### G5e.3 · P09e 共同前沿的方向份额

main@bd61c45 加工作区。direction_scope 独立审阅指出先分面再逐面取整会多次使用方向尾数。G5e.2 退回明确单次来源、固定方向与未触材的条件份，限定设计复阅通过。G5e.3 从 G6 propagation_catalog.view、H5 motion.front、traffic._partition 到 E2 portions 的条件签发与实际分支接续，独立复阅关闭 5.2。删除了原数组约束后不可达的重复判断。回退保留前组实际传播，不得只退分面或只退 G6 权重。未覆盖持续场与 P11。

### G5f.2 · 直接受理和可辨征象

main@bd61c45 加工作区。field_handoff 独立审阅 5.9–11，确认 H4/E5 已经随本域结果签收，发现 H5 仅等候、未逐项取证，E2 在下一次测量成功前就会清掉待领引用。属于本组 5.9 直接受理遗漏，未发现提前放行或漏算实际伤情的依据。

G5f.2 在 E2.field_ledger 的 distributed、acceptance 和 H5.exterior_fields.distribute 同步收回清偿职责。原分发、来源、全体签收齐备才解除对应等待，已成项可重领。field_handoff 限定复阅关闭 H4/E5 的受理及解除。5.10 生产端已交，5.11–12 与 5.30 保留 R6 实际采用，5.9 仍缺 H2。两端按同一变更回退，不能单独撤掉取证或恢复提前清项。未覆盖 P11 和产品登记。

### G5b–f · 已交部分联合审阅，至 G5f.2

g5_combined 独立只读审阅 main@bd61c45 加工作区。未发现新增组合阻塞。依据为 E2.field_exchange 先收原段、同组确认再扣额，field_ledger 分开外部时程和可入舱量，H3.intake、environment 和 service 按舱内实存继续流转、暴露和解除。原场关闭仍可领原段回执。H4/E5 签收引起实际发布，X4.agenda 再入后 H5.exterior_fields 才清等待，缺证不越时。该轮未重审已有几何、分配算法和其他会话的工作。

本组尚未整体通过。下一项为 [P09f](impact.md#p09f-持续场对建筑材料的影响) 的 5.1、5.4–5、5.9。5.11–12、5.30 等实施1 [R6 的 6.23 和 6.26](../2026-12-24-fix-runtime-dependencies-and-access/tasks.md) 实际采用后合审。第六组还依赖 [X2 的 S4–6、S9](../2026-12-24-define-campaign-saves-and-branches/tasks.md)，第七组再共同登记。回退时 H5 外场、E2 分发与联合确认、G3 实际范围、G6 冻结内容及 H3/H4/E5 对应受领一起处理，只撤本案条款，保留其他会话改动。此处为工作区依据，尚无本组独立提交。

### G5g.2 · P09f 限定设计复阅

main@bd61c45 加工作区，thermal_design 独立只读审阅 P09f 的 5.1、5.4–5、5.9、5.32–33。G5g.1 在阶段切换才收尾量，遗漏了同刻新落脚可能先取得旧支承。G5g.2 补回首轮物理裁决，按原接合及新旧共同载荷认领，旧支承先失效，再裁新落脚。限定复阅以 physical_cut._compose、destruction.include_loads / evaluate 和 publication._cohere 为依据解除阻塞。用户已选仅局部受热。此处不判实施、R6、P11 或产品登记。

### G5g.3–6 · 局部受热、真接触及材料交接

main@bd61c45 加当前工作区的 G6.propagation_catalog、building_kit、G3.field_survey、H1.origin、H2.solids、thermal、destruction、fracture 及 E2.physical_cut、publication、field_ledger。本组共同切换。仅涉及 H5 材料请求的签发和受理，不改 R6 的角色读取、H2.verify_loads、X2 的终局或既有 H3 入舱交接。

- heat_physics 独立组审发现 Fracture 拆开采样后遗留一次旧变量引用，且热格与瞬击同格时缺 H1 的 chunk。G5g.4 改用相应份的样本、沿用原页身份。限定复阅关闭两项。
- heat_geometry 发现入舱面的齐面判据不宜直接用于热面。G5g.5 热面在初读与运动边界都严格判外侧，保留入口齐面。限定复阅关闭该项。另发现原格两侧用不同运算求同一界面可有空隙或交叠。G5g.6 在 Solid.grid_box 统一相邻整数地址两端，H1 原窗、H2 热段与实触、G3 取面共同采用。
- heat_receipt、heat_physics 和 heat_geometry 的独立组审均指出已耗空的格仍可触发 P05 的条件分支，以及已结热段在临界时刻被清掉、无法沿原效果交解除。heat_physics 另指出分裂复制全部落点和主材随遍历改变两处既有问题。本组可直接引发，归 H2 原方修复。G5g.5 退回补强 P09f、5.34、影响和双向约定。heat_receipt 复阅截止与共格，heat_physics 复阅载荷、落点、主材及共格，限定设计阻塞解除。
- G5g.6 按已过热段扣减后统一取瞬时样本。真实接触点仅随保留该点的剩余岛，主材只在原材消失时按层重选。原热段经物理裁决后只留已结来源和 H2 物理引用，在同一时刻的后继分发中先核原据再交解除或续接，未重新放出前不得恢复计量。

**G5g.7 限定复阅。** G5g.6 遗漏格界反算可能漏枚举、同刻第二次切割或空件再次入选可能清掉已结凭据、贴地残片可能被当作悬空。G5g.7 按同一平面修正首尾格并筛选实交，活动热段和已结证据分别清理，续接无需对不同类型求等；地面以实际接地面判，人物及车辆离散接触仍唯一。heat_geometry 复阅 Solid.cells / grid_box 至 H1、G3、H2 关闭几何阻塞。heat_receipt 对最新工作区从 Thermal.retire、Destruction.adopt、field_ledger._thermal、publication 至 acceptance 确认同刻再次切割、空集解除与瞬时条件份已承接。heat_physics 复阅 Fracture.split、Frame.describe、Pressure.redistribute 与截止状态，关闭承载和凭据问题。该组局内阻塞已清。未覆盖 R6、P11、正式登记和运行表现。

**续接范围。** 第五组仍有 5.11、5.12、5.30 未结。实施1 [R6 6.23、6.26](../2026-12-24-fix-runtime-dependencies-and-access/tasks.md) 负责实际历史介质投影及 B2 采用，接完再独立合审第五组。P11 按第六组依赖等待 X2 同点、截止与历史供给，H2 内片格式 5 和未来整组清单切换分开。第七组尚未登记。上述代码、对应 README、双向交接与规格一起回退，H2 的原压力核对、其他会话的同文件条款均不属于本组。未生成新提交。

### G5 合流 · bd61c45 并行工作区

独立只读 h5_fifth_closure 追到 R6 真实消费。原取样、近远景一次消光与用途隔离已有。G5h.1 的三个实质遗漏为前景烟层在无背景时无从察觉、末帧遮蔽取到旧位、连续几何移动被当作分片突变。5.11、5.12、5.30 保持打开，5.21 中合流受影响的部分重开。实施1 已重开 6.26 并在[共同索引](../../../../模块概要设计/跨模块交接.md#烟幕与存取交接)明确不并写，本案接同一路修复。原材料分项结论不变。

### P11a.1 · 6A 设计

独立只读 p11a_design 核 X4 A2、B4 唯一整包引用及释放次序，无设计阻塞。采纳只让 B4 获得 motion 的范围、已确认位置与已采用行，X2 原证明保留 pending。X4 先撤队列，E2 在所有者释放时收回续证、轨迹及本方提议，H5 丢弃候选、外部引用及旧器件回调。

### P11a.1 · 6B 设计

独立只读 p11a_design 确认 6B 的 establish、mount、restore_all、ready_all、重收次序和原版预期兼容。采纳按实际已发回建、保留旧目录可读与清理、历史时刻不继承原运行授权、多窗连续起点反查。正式登记的整组准入另属 6.12–13。

### G6A.1 · 实施与独立审阅

p11a_handoff 独立只读审阅 bd61c45 加工作区，未发现本组实质阻塞。6.32–33 由 world/entry 的 _public_motion 和 visibility/entry 的 _motion_request、reconcile 使用同一 A2，用途不符由 assembly 拒绝，原开局例外保留。6.15 由 Assembly.close 先撤调度，projectiles/traffic.close 与 exterior_fields.close 放开实例持有内容、候选、续证及探测，E2 的 portions 和 flight_round 撤回签发端。回退分界为两处 entry 的 motion 声明与采用同退，H5 两文件释放改动独立。未覆盖 6B、P8、正式登记和终局。

### G5h.1 设计复阅

h5_fifth_closure 只读复阅确认三处原问题已落实到设计。实施2 沿同一受限窗口修复，实施1 保留采用。

### G5h.3 · 观察合流收尾

独立只读 h5_fifth_closure 在 G5h.2 认定原段末帧修复有效，指出匿名前景键引用、薄层叠加、与背景合并时抢占地点凭据及远处跳变误切连续位移。本案已将 G3 [原段采样](../../../../game/spatial/observation.gd)的光程交 E2 [同射线叠加与视限](../../../../game/world/sensory_view.gd)，B2 [视觉](../../../../game/perception/senses.gd)与 [注意](../../../../game/perception/attention.gd)保留漏看及匿名烟幕，不给地面票。E2 [changed](../../../../game/world/field_ledger.gd) 只核每次实际变化同刻两侧。G5h.3 同人限定复阅已关闭三项和修复引入的问题。合并既有分项，5.11、12、21、30 有实际依据。第五组分组审阅结束。回退 G3 观察/场光程、E2 介质投影和 B2 烟层同退，保留 R6 其余改动。R6 6.26 由原案登记。

### G6B.3 · P11a 原窗口和场段

独立只读 p11a_handoff 审 E2，p11a_design 审 B2。第一轮确认浮点与分度不一致、场段换代或额度耗尽旧口、原脉冲联系、退岗未结记录及回看缓存、个人轮次和观察票有实际或缺证时阻塞。第二轮继续指出同主体兄弟槽、未按目录确认分度和整片轮次可跳过首轮。原项均经第三轮限定复阅关闭。

6.34 由 [Chronicle.reopen_sources](../../../../game/world/chronicle.gd) 依实际发布重建，按原槽、效果、合入位置和固定或移动来源核证，保留中断与实发锚点。E2.ready 按原始场段、局部负荷及 [已批准入舱](../../../../game/world/field_exchange.gd) 复原历史，缺证退候选。6.35 经 [B2](../../../../game/perception/service.gd) 本人取源重开，按原流已付区间与窗口、唯一观察票核对。历史只交原引用，退出者不补采。旧轮次不能跳过新局首次通知。回退为 E2 world/4、原路径、场派生、B2 personal-perception/2 的采集与恢复同退。外层 X2 清单、H5 自有片与其他原方准入仍归余项，未据此宣布第六组完成。

### G6C 设计 · P11b

独立只读 p11a_design 基于 bd61c45 和本次工作区审阅。X4 先收齐 proof 再取 A2，不依赖 reconcile 顺序，原方保留旧版来源到候选核对。采纳 E2 供给遗漏及 WP5、HP8 场景错挂，补任务 6.36、双方索引并归位，原审阅者限定复阅已关闭。

### G6C.1 与 6D 设计

6C.1 独立只读 p11a_handoff 查出重开漏已结束受领和原代次，p11a_design 查出 H4 当前分信未对齐原输入与真实医疗确认。修正为同一次原事件扫描对直接信、原收件方贡献与 ack，同原发布前截面核人员或设备及安装代次，H4 用已核过的个人提交与原信核输入和确认。交原审阅人限定复阅。

6D 设计独立只读 h5_fifth_closure 审 P11c，无实质阻塞。采纳独立 H2 实际终止、转换前原片身份及当前截面只读取证的交付要求。

### G6C.3 · 直接受领

6C.2 两位原审阅人确认主要修复有效，指出缺原信的孤签和回执类型先读后判。6C.3 [原信](../../../../game/world/chronicle.gd)从分发号识别缺信，原贡献与签收逐一对应，[人员提交](../../../../game/health/checkpoint.gd)先核回执类型。独立只读 p11a_handoff、p11a_design 分别关闭上述项。6.36、6.7、6.18 在 [E2](../../../../game/world/field_ledger.gd)、[H4](../../../../game/health/entry.gd)、[E5](../../../../game/equipment/entry.gd)、[H5](../../../../game/projectiles/entry.gd) 的原信、双方全量与旧版核对具备依据。6.4、6.8、6.17、6.19 仅其中直接段部分，发出、待命、窗口、在途及其历史仍待交。回退按 P11b 各方入口、同点原信与两片版本同退。

### G6D.3 · P11c 持续热段

同一工作区 6D.1 独立只读 p11a_handoff 复阅 E2 当前截面、A2 和 H5 匿名对照，无新增阻塞。h5_fifth_closure 对材料原证指出覆盖未结旧段与漏核原格。6D.2 按 [E2 原发布](../../../../game/world/material_origins.gd) 核独立 H2 截止和同刻交接，H2 按该次物理变动之前的截面复取 [耗用](../../../../game/structures/destruction.gd)，保留零时长差别。原审阅人确认旧段结清，发现同格其他层可能冒充原材料。6D.3 [受热格](../../../../game/structures/thermal.gd) 沿 H1 窗口核原层、材质和局部截格，已由原审阅人限定复阅关闭。6.6、6.20 已交。H2 格核对、E2 场重建与 H5 材料区间同退，不涉及终局 6.26。

### G6E 设计 · P11d

独立只读 p11a_design 对照 E5 许可选择和现行 C2 旧部署，指出同车零间隔不证明原段已解除，撤销备份授权也不能误关主功能。两项已修订入 P11d 和双方交接，限定复阅确认已关闭。

### G6E.1 · P11d 原方出局

p11a_design 独立只读审阅 bd61c45 加本次工作区，从 D4 冻结结论到现行 X2 调用及原方副本，无实质阻塞。6.28 [身体出局](../../../../game/people/body_register.gd) 经最后在场点结清后复制，6.29 [原件出局](../../../../game/equipment/continuity.gd) 经已成耗用与损坏后撤旧任务和许可。原方段不丢弃。同局恢复不进入新部署。回退为两处出局、原件旧部署、自动反应判据与 LoadSources.end_exterior 同退。S6 新版登记和 P8 对原段的间隔、重绑与解除仍由各原方承接，不能将未获依据的新部署算作已续接。

### G6F 设计 · P11e

h5_fifth_closure 独立只读复阅 D4、E2 来源副本及 H1/H2 的实际地点入口，设计无实质阻塞。采纳两处实施约束。衍生实材也进入首次承载重算。动段须在发布前以修订后几何按新场时间原点复核，不能只在重返时才发现。

### G6F.2 · 6.26 地点材料

独立只读 h5_fifth_closure 审阅 bd61c45 加 6F.1 工作区，指出 [切割](../../../../game/structures/fracture.gd) 未切部分可能仍引用实时材料。6F.2 在 [H2](../../../../game/structures/destruction.gd) 交付前分离材料和几何，[地点](../../../../game/structures/site.gd) 分离 H1 底稿。原审阅人限定复阅确认关闭。截止、局部实材、动段复核、原件与衍生件承载和 H1 定向接收无其余实质阻塞。6.26 已交。回退为 [H2.evolution v2](../../../../game/structures/damage_entry.gd)、[H1.finalize](../../../../game/structures/layout_entry.gd)、两方地点内容与首次承载同退，不含 X2 新写法或 P8。

### G6G 设计 · P11f

独立只读 p11a_handoff 从 bd61c45 的实际分信和当前工作区指出，旧 H3 分配没有新式留存范围，直接依现行格式核对会误拒合法旧接触。按 6G.2 把既往贡献与原信核对纳入本组，残量只认当时实发，不回写也不恢复旧运行。原审阅人限定复阅通过。

### G6G.4 · 旧分配原方 6.9

bd61c45 加并行工作区。独立只读 p11a_handoff 于 6G.3 发现旧式 emission 与被打断的发出需要区分，旧分信和签收必须同时核到实际发布。6G.4 [E2 分配恢复](../../../../game/world/portions.gd) 沿已成贡献和同一 [发布信封](../../../../game/world/publication.gd) 复取分信，[原余量](../../../../game/world/world.gd) 对已签收的原信与发布核实。原审阅人限定复阅两处均关闭。6.9 交 E2 的原方判断，不含 6.10–13 的整组资格、6.3/23 的新在途状态。回退为三处同退，当前 /3 写出不变。

## 5.30 与 R6 6.26 接续

G5h.3 通过结论仅对[偏轴前景遗漏](../2026-12-24-fix-runtime-dependencies-and-access/review.md#r6-接手续审)失效。G3 既有取样和 E2 匿名归并负责，随 R6 6.26 一起复阅。5.30 重新打开。

5.30 已随 [R6 6.26](../2026-12-24-fix-runtime-dependencies-and-access/review.md#r6-接手续审) 完成修订及独立定向复阅。两处 observation.gd 一并回退。此结论不涉及 P11 整体。


### 6.26 原方交付

bd61c45 加共享工作树，独立 u1_site_review。H2 material_history 在 before_end 及原局历史恢复中以原热段、原材料、实际覆盖与截止时刻结清未写入的局部剂量。Battle.closing_material_history 按历史权取用，S4 原片不变。见 [U1 A5](../2026-12-24-define-battle-extraction-and-unit-continuity/review.md)，同退局部时序 8.1。


### U1.3 联动 · 离场截止

exit_vp 对 bd61c45 加 U1 修订 11 的局内路径只读复阅通过。[U1 处置](../2026-12-24-define-battle-extraction-and-unit-continuity/review.md)。W17 逐票终止与已出车继续、E5 支持失效、同源入舱结清和实际离场解除已有原方实现。未获准在旧式分配页恢复 H5，6.27–29 的共同存取及发布按 P11 后续责任保留，本案未登记产品入口。


### U1 修订 12 · 取证接口

exit_vp 独立只读审阅设计及实现，u1_integral 整体复阅。E2.flight_match v2、E2.cabin_balance v1 已按各方实际消费连接，三方票据未见新增阻塞。见 [U1 交付结论](../2026-12-24-define-battle-extraction-and-unit-continuity/review.md)。该结论不包括 P11 其余在途、窗口、原件与第四版准入，不代替第七组启用。

## 第四版联合交付 · U1 修订 14

基线 bd61c45 加共享工作树。以下为独立只读审阅与主方处置，未运行测试。

第六组由 final_personnel 审阅 E2 与 H5，final_assets 审阅 E3、E5、H3。原问题包括贡献与槽未双向核实、子段时序、目标回执、测量进度、H2 受领、待命消费及跨场截止。E2.portions v4 由真实原信还原，H5 traffic 与委托、原签收、原工作逐一对应。E3、E5 按 D1、D2 和实际测量恢复，H3 截止舱内余额，H4 与 E5 仅保留已成后果。S9 只追原发、分信、委托和签收。独立复阅关闭。
 
第七组与整体由 final_command、final_assets 从 Product、Battle、A2、S4、S9 反查。已装配 H5，原版无 H5 由缺席证明和 E2 原槽共同判定。B3 采用 E3.reading，X2 不解释业务分片。原时间点恢复，后继场不用旧在途。交接和两张图均已同步。

回退边界为本组原方、首次使用、存取声明及 Product 版本。已写第四版的档案保留，不用旧写方覆盖。未新增 Git 提交。本组沿用 [U1 双向协议](../../../../模块概要设计/跨模块交接.md#单场战斗与部队延续)。

## 2026-12-24 正式归档依据

独立只读审阅者 archive_vehicle 按 bd61c45 加共享工作树复审，版本固定在归档前提交 d2f1caf（游戏实现 8a85ebc）。第 1–7 组与 P11 已接入。H3 仅处理受托内部，H5 独占外续，取消旧地点输入。保留同点原槽、真实受理和历史证明，防止离场作用重复扣付。 没有阻塞本范围归档的实质遗漏。按第四版共同切换，原方、消费者和版本声明不可分拆回退。保留旧轮次的发现及处置，下游界面、连续播放和自主决策不计为这次接通。未做运行测试。
