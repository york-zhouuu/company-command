# 正式开发任务

[范围](proposal.md) · [影响](impact.md) · [概要](design.md) · [详细设计](detailed-design.md) · [条款](specs/依据.md)

用户已确认 Q1 B、Q2 A、Q3 A 并授权按修订 3 实施。以下五组均为重要组，各组记录独立回退范围，含双方约定。获提交授权后保留独立提交，不拆分必须共同启用的版本。每组按所列边界独立只读审阅，最后沿本人选择、资源、实际后果、获知、撤出与恢复作整体审阅。任务完成时由主 Agent 在原行登记实现与采用位置。未到第 5 组不对正式场次发布新内容，不设过渡执行路径。

## 1. 已知目标、真实部位和各人授权能对应

前置为产品决定和 CA1–2、J3。重要性在于防止拿已知目标反查真相或替同伴答应。审阅从 C4 可取材料与 E3 可提交范围分别查到原点。范围含 G6 方法与部位定义、H4 可用部位、H1 生成定位、B2/B3 个人依据、D1 与 E3 估计。第 2 组首先消费同版功能与许可。与模型线分开修改资源和记忆入口。方法定义、原件及许可同版启用，回退连同后继对这些原件的引用。

- [x] 1.1 G6 按 IM1、I01 冻结 interaction 方法、阶段、用量、工具和限制，有引用无定义退内容方。 见 game/resources/interaction_rules、action_methods.freeze。
- [x] 1.2 G6 按 IM1、I01 交付局部机构、端点、感应、控制和失电定义，方法消费与生成分别取用。 见 game/resources/interaction_rules.pose、entry.interaction_rules。
- [x] 1.3 H1 按 J3R、I01 在开局生成与原件保存消费 1.2，受控件与安装面沿宿主可追，拒绝不一致引用。 见 game/structures/blueprint._portal、site.attach。
- [x] 1.4 H1 按 F01、I02 移除旧静态匹配，接 E2.location，按当点侧别、材料、变换和用途定位，歧义不猜。 见 game/structures/origin._locate、_surface。
- [x] 1.5 H1 按 J3R、I02 在正式入口分别授予 D2、E3 局部 contact，失效重取，修正 J3 接入说明。 见 game/structures/layout_entry.contact、J3。
- [x] 1.6 B2 按 KM1、I03a 将确实辨认的面、来源、误差和触觉交本人，隐藏机构不外发。 见 game/perception/senses、world/publication、stimulus_contacts。
- [x] 1.7 B3 按 KM1、I03a 从实收原包交 interaction_basis，区分原话、本人辨认和记忆，过期撤权。 见 game/memory/entry.interaction_basis、interaction_evidence。
- [x] 1.8 D1 按 IA1、I03a 仅向有 C4 本人资格的估计用途投影已知边界，拒绝越权取材。 见 game/action/authority_entry.interaction_material。
- [x] 1.9 E3 按 IX1、I03a 以 1.8 和公开方法交 estimates，保留未知与区间，不查实际可用性。 见 game/action/entry.estimates、interaction_choice.estimates。
- [x] 1.10 D1 按 IA1、I03b 将新方法接入本人请求、适用责任段、任职资格和证据核对。名单与消息签收不替代签署。 见 game/action/consent._submit、step。
- [x] 1.11 D1 按 IA1、I03b 解释有界组合、步骤限制、替代人与撤回，逐人按所传共同约定核交集，失效通知 E3。 见 game/action/interaction_choice、consent.exchange、refresh。
- [x] 1.12 D1 按 IA1、I04、I07 接入逐步费用、原选择修订和截止，给 D2 可用额度及 E3 结费依据，保留其他工作已付部分。 见 game/action/consent._quote_scope、expense_current。

- [x] 1.13 G6 按 IM1、HP1、I04c 将共用功能映射到实际独占部位、组合与允许替代范围，内容缺失退原方。 见 game/resources/medical_catalog、interaction_rules。
- [x] 1.14 H4 按 HP1、I04c 给 D2、E3 指定功能的可用部位组合，变化按原伤情边界通知。 见 game/health/body.options、service.usable_parts、_combine。
- [x] 1.15 H1 按 J3R、I10b 在开局生成采用机构连接和必需方向的真实可通条件，单向及无法解锁不得伪装连通。 见 game/structures/blueprint._connectivity、frame.connections。
- [x] 1.16 D1 按 IA2、I03c 绑定根选择、本人路线与 D5 原承诺和分配，根额度跨段累计，取消传至未成后续。 见 game/action/consent.segment、segment_cost、_task。
- [x] 1.17 D1 按 IA2、I03c 生成有受邀人的可读约定，核 B1 实际传递且经 B3 取得的本人原句，退出新用途的整份私有计划比对。 见 game/action/interaction_choice.text、consent._invited。
- [x] 1.18 B3 按 KM2、I03c 给 D1 已辨原话与后来取得的有界线索，未读或歧义不擅选。 见 game/memory/interaction_evidence.select、later。
- [x] 1.19 D1 按 IA2、I03c 采用新增线索，依原签条件绑定或停止该段，保留采用时点。 见 game/action/consent.locate。
- [x] 1.20 D1 按 RA4、I04b 核本人工具预留、转让、撤回和实际分配，照原座位规则保留双方独立签署。 见 game/action/consent._tool_method、contribute。
- [x] 1.21 D1 按 KM2、I04c 给 D2 本次 P7 用途范围，记录采用依据。原决定不依赖的请求不增加签署。 见 game/action/consent.submission、adopt_submission。
- [x] 1.22 D1 按 IA1、I04b 把 D2 核定的当步实物、控制组及原分配交 D5.action_scope，限定接收方和时效。 见 game/action/consent.allocation、command/orders.action_scope。

## 2. 同一批工作的身体、物件和空间可以一起裁决

依赖 1.1、1.5、1.10–14、1.20–22 及现行 CA3。重要性在于所有原入口会争用同一资源。审阅覆盖旧申请者和新用途、整批费用、保留与实占、争用解除。G3、E4、D2、B1、E3 共同替换需求计算和采用。E5 本组先供工具资格，E2 同版确认预留。回退含两处原方、全部调用端与第 3 组开始的几何依赖。

- [x] 2.1 G3 按 SG1、I06 交按局部时窗裁剪的组合外形、触及、相对扫掠及未覆盖范围。 见 game/spatial/operation_window.measure。
- [x] 2.2 E4 按 TP1、I06 消费几何，按用途分别给 D2 交拟占冲突、给 E3 交可达和安全前缀，保留已重叠时的脱离条件。 见 game/traversal/entry.operation。
- [x] 2.3 D2 按 RA1、I02、I04 接 H1.contact 和 D1 原权，独立复核本步实际控制组、工位和用途，不信任申请人填的容量。 见 game/action/reservations._requirements。
- [x] 2.4 D2 按 RA1–2、I04–05 替换同键覆盖的整理，按真实来源去重、合计独立份额，旧持有和新增分别计。 见 game/action/claim_batch.collect。
- [x] 2.5 D2 按 RA2、I06 将 E4 的相交时段与实际持有、释放边界和剩余容量共同纳入选批，不用顺序裁平局。 见 game/action/claim_batch.account、select。
- [x] 2.6 D2 按 RA1–2、I04–05 将额度、已准分配、座位预留和整组份额一次裁清，无权者不影响合格组。 见 game/action/resource_use._select、consent.assess_batch。
- [x] 2.7 D2 按 RA3、I04–05 正式开放 E3.interact 用途，按代签收、归还或退未领部分，迟到释放不动新代。 见 game/action/reservations.operate、resource_use.settle。
- [x] 2.8 D2 按 RA2–3、I05 在相关实际变化时重收关联争用，保持截止，无变化不轮询。 见 game/action/resource_use._wake、cancel。
- [x] 2.9 E3 按 RA2、I05–06 接入原移动、搬运、救援、车组和装备作业的真实份额与组合外形，原持有未交接不清退。 见 game/action/occupancy.scheduled_paths、rescue._continue_transport、equipment_work、walking。
- [x] 2.10 B1 的通信按 RA2、I05 采用同轮占用和退回。原消息窗口处理重试，思考不虚占肢体。 见 game/action/reservations.media_for、resource_use.media。

- [x] 2.11 E3 按 RA2、I05 将查阅、信号及器材观察接入相同占用。纯注意力转向继续沿 focus。 见 game/action/followups._receive、resource_use.media_keys。
- [x] 2.12 D2 按 KM2、I04c 声明 B3.memory 和本人依据权限，首次依赖时只取 basis 状态，留采用结果及 D1 原证引用，失效退 D1。 见 game/action/reservations._first_use、consent.adopt_submission。
- [x] 2.13 D2 按 HP1、I04c 把 H4 可用组合与独占部位、原持有一并选批，多个功能共用同一实际肢体。 见 game/action/claim_batch.combinations、health/service.usable_parts。
- [x] 2.14 E5 按 EP2、I04b 前移 tool_use，给 D2、E3 同一实物的资格与有效界线，不含实际读写权限。 见 game/equipment/equipment.tool_use。
- [x] 2.15 D2 按 F04、RA4 在裁前取 E4 通路、E5 资格和 D1 当前同根分配，清除旧的仅兑现时查通路路径。 见 game/action/reservations._apply_for、_access。
- [x] 2.16 D2 按 F03、RA4 接入工具预留、换权、失效及消票，移除工具必须有座位容量的假设。原实占不能强转。 见 game/action/reservations.tool_request、eligible_ticket、redeem_tool。
- [x] 2.17 E2 按 RA4、I04b 接 D2 与 D1 真实贡献后确认预留变更，失败保原权。退场按原物件和人员范围撤销。 见 game/action/reservations.prepare、withdrawal、world/publication。

## 3. 正常启闭、外力和结构受损产生同一现场

依赖第 1 组原件、第 2 组几何及 P3–4。重要性在于同一结构同时影响通行、感知与在途作用。审阅 H2 唯一建筑贡献、E5 实际用量和 E2 最早结清点，追到 G3、E4、B2、H5。第 4 组首次采用完整实体运动结果。新结构解释、物资、物理结清、D2 的空间唤醒及全部空间使用者共同切换和回退，不触碰 H3 车体控制。

- [x] 3.1 E5 按 EP1、I07、I09 交安装点供能的受限用途，给可用段、消耗原件与失效时刻。 见 game/equipment/equipment.operation_power。
- [x] 3.2 H2 按 HO1、I09 从冻结原件生成受控行程，交 operation 预览及本步驱动贡献，未确认不得移动。 见 game/structures/drive.issue、structures/damage_entry。
- [x] 3.3 H2 按 F02、HO1 删除偏离初姿即失效的判断，合并角度、锁止、支承、材料和断裂对实际开口的影响。 见 game/structures/destruction.original_opening、structures/drive.intact。
- [x] 3.4 H2 按 HO1、I09–10 用 E5 供能、实际感应与保持关系驱动自动启闭，掉电、松脱、延迟回位各有最早边界。 见 game/structures/drive._automatic、next。
- [x] 3.5 H2 按 HO1、I10 统一有效预测、推进、停止与 adopt，断裂以已达姿态接续，被动作用仍交原受力方。 见 game/structures/drive.resolve、structures/destruction。
- [x] 3.6 E2 按 WO1、I10 在 PhysicalCut 纳入无受损时的起动、触碰、静止阻挡、失控和原有损坏，保留同刻已成作用。 见 game/world/physical_cut.compose、retained_signal。
- [x] 3.7 E2 按 WO1、I10 收齐操作、物件与结构必要贡献才发布共同结果，退回未成部分，保留独立作用及各方回执。 见 game/world/physical_cut._compose、world/publication。
- [x] 3.8 E5 按 EP1、I10 按实际已成段和原作用号入账，未投入份额释放，重复通知不重扣。 见 game/equipment/equipment.operation_power、world/operation_proof._supply。
- [x] 3.9 G3 按 SG1、I09–11 以结构唯一路径处理旋转、相对接触、感应区进出、净空及遮挡，撤销过期预测。 见 game/spatial/structure_sweep、spatial/timeline。
- [x] 3.10 E4 按 TP1、I11 在真实途经的每处核组合净空和支承，未点名资源亦受约束。原认知规划和车辆入口保持分离。 见 game/traversal/conditions、traversal/site。
- [x] 3.11 B2 按 KM1、I11–12 从同版空间及真实刺激取得可辨片段，无预告式透视。 见 game/world/sensory_view.visual、perception/senses.vision。
- [x] 3.12 H5 按 SG1、WO1、I11 沿在途用途消费同段结构曲线与变化点，失效重取，保持已成接触。 见 game/world/physical_cut.moving_members、spatial/structure_sweep。

- [x] 3.13 H2 按 HO2、I09 重写关节支承和挂件失效，真实断接才按损伤处理。 见 game/structures/drive.intact、structures/frame。
- [x] 3.14 H2 按 HO2、I10 在本件坐标计算材料破口，退出原位投影缺件判据。挂件扫掠仅排除相容接触。 见 game/structures/destruction、structures/drive._contact_remains。
- [x] 3.15 E2 按 SG2、I10b 交初始、变更和移除的局部 opening_regions，受限供应真实口沿和感应区。 见 game/structures/drive.regions、world/entry、spatial/index。
- [x] 3.16 E2 按 WO2、I10b 交已确认的 structure_motion，并在移动审查前提供实达曲线与终姿。 见 game/world/physical_cut._moving_surfaces、spatial/motion。
- [x] 3.17 G3 按 SG2、I10b 重建非实体局部边界索引，接入普通并发扫掠和提交复核，原静态替代判断退出。 见 game/spatial/index、spatial/review。
- [x] 3.18 E2 按 WO2、I10b 核 H2 签发的单次控制引用，经受限接触收齐。保留救援清障及其他物理用途。 见 game/world/physical_cut.accepts、structures/drive.valid。
- [x] 3.19 E2 按 WO2、I10b 在中断重算撤未成控制、物资与接触，分别保留已成区间、刺激和停止。 见 game/world/physical_cut.retry、earned、retained_signal。
- [x] 3.20 E5 按 EP2、I10b 把自动负载并入实际供能计划与实付，给 E2 安装、复电、失效和耗尽变化。 见 game/equipment/equipment.operation_power、structures/drive.motor_loads。
- [x] 3.21 E2 按 EP2、HO2、I10b 将身体和设备变化引到有关控制的同刻后继，已成段不翻案。 见 game/world/physical_cut.changed、structures/drive.resolve。
- [x] 3.22 H2 按 HO2、I10b 接首次在区、停留、进出与复电，沿 collective 登记无人时的下一界线。 见 game/structures/drive._automatic、next。
- [x] 3.23 E4 按 TP1、I10b 给等待方实际首次可行或需复核的界线，含未点名开口、不同编组和动态负载。 见 game/traversal/entry.operation、spatial/operation_window。

- [x] 3.24 D2 按 I10b 在 3.15–17、3.23 提供实际区间后登记异键空间争议和容量的最早重办点，改变或撤回只动受影响订阅。 见 game/action/resource_use._wake_window、next_at、collect_due。

## 4. 本人能完成、交接、停止并获知实际工作

依赖前三组。重要性在于 E3 同时连接主动者、被动后果、既有专项、本人所知和撤出。审阅从各人决定追到物件变化，再从玩家所知、履责与死亡反查。实际步骤、个人回执、归因和离场同组接入及回退，G1/G2 和 X3 不能直接控制。

- [x] 4.1 E3 按 IX1、I03b、I07 将 interact 接入正式装配、收集、受理和修订，用 D1 当前许可，回本人有限结果。 见 game/action/entry.interact、action/interaction._input。
- [x] 4.2 E3 按 IX1、I07 把组合逐段交原步行、救援、车辆、设备及通信入口，超出授权退本人，不替别人提交。 见 game/action/interaction.settled、action/consent.continue_work、action/followups。
- [x] 4.3 E3 按 IX1、I02、I06–07 经 E4 接近，现场用 H1 重新定位。只有本人取得的线索才能绑定条件目标。 见 game/action/interaction._place、_access、action/walking.approach。
- [x] 4.4 E3 按 IX1、I04–05 逐步申请并签收 D2 许可。无有效整组许可不发起，撤回只归还未用部分。 见 game/action/interaction._claim、_schedule、action/reservations.operate。
- [x] 4.5 E3 按 IX1、I07、I09–10 接 E5 工具、H4 功能、C5 限制及 H2 贡献，把实际工作交 E2，确认后推进。 见 game/action/interaction._able、prepare、_inputs。
- [x] 4.6 E3 按 IX1、I07、I10 消费已成、截短和失败回执，D1 按已付段结费，保留实际位置和可接续进度。 见 game/action/interaction.settled、_paid、action/consent。
- [x] 4.7 E3 按 IX2、I08 处理等待、截止、主动暂停和恢复，区分继续占用的支承、超限重选与纯技术复核。 见 game/action/interaction._suspended、collect、_deadline。
- [x] 4.8 E3 按 IX2、I08 用各自选择交接控制，实际增量取得前旧人保留可维持部分。撤回、失能或失支转真实后果。 见 game/action/interaction._claim、prepare、_stop。
- [x] 4.9 E3 按 IX1、I11 让原步行或搬运按许可串接常规操作，通行前另取实际前缀，不借开门权改变编组。 见 game/action/walking.retry_opening、action/rescue._try_opening、action/interaction.opening。
- [x] 4.10 D2 按 IX3、I12 交本人可感片段和工作关联，拒绝不泄露后台原因。 见 game/action/reservations.resistance。
- [x] 4.11 B2 按 KM1、I12 消费原片，分别处理辨认、关联、本人变化和复查点，遗漏不生成已知结论。 见 game/perception/senses、perception/attention、perception/delivery。
- [x] 4.12 E3 按 IX3、I12 经 action_view 给本人进度，各自签收，不以他人答复替代。 见 game/action/entry.action_status、action/interaction._input、memory/service。
- [x] 4.13 E3 按 IX3、DE1、I13 在冻结点只读合并 D1 原投入与 E2 实效，含尚在保持和零扣量段，同效同人去重。 见 game/action/interaction.participation、action/authority_entry、command/assessment_entry。
- [x] 4.14 D2 按 RA3、IX2、I14 处理换任、收权、伤亡和撤出批，撤出失败不提前释放，确认后清相关后续。 见 game/action/reservations.withdrawal、action/resource_use.retire。
- [x] 4.15 H2 按 HO1、I14 在有效离场或失支时结束人工驱动，余下真实运动仍进入 E2，不新增另一套离场确认。 见 game/structures/drive.resolve、action/interaction.departed。

- [x] 4.16 E3 按 IA2、I03c 由已签段启动原专项，分离本人签发和内部执行，原决定撤回时停止相关子段。 见 game/action/consent.continue_work、action/rescue.begin_signed、action/equipment_work。
- [x] 4.17 E3 按 RA4、I04b 在受理和领取前取工具资格。预留、转让与实际交接分路，实际取得才同组消票。 见 game/action/interaction._inputs、action/reservations.redeem_tool。
- [x] 4.18 E5 按 EP2、I04b 交真实工具交接或启用贡献，失败不转移持有关系。 见 game/equipment/equipment.tool_use、equipment/workshop.apply_input。
- [x] 4.19 E3 按 HP1、I04c 续办复核原占部位，换手须在授权内且取得新占用。 见 game/action/interaction._access、_able、action/resource_use。
- [x] 4.20 E3 按 I10b 为停步、搬运和接近工作登记最早可行点、变化订阅和撤销，不能等不相干调度。 见 game/action/walking.collect_due、action/rescue.collect_due、action/interaction._alarm。
- [x] 4.21 E2 按 KP1、I12 把实际接触的有限触感交本人，不能从资源落选构造刺激。 见 game/world/publication、world/stimulus_contacts。
- [x] 4.22 E3 按 KP1、I12 交实际用力和停止片段，B2 可按同一来源去重。 见 game/action/interaction.prepare、_notify、perception/senses。
- [x] 4.23 B3 按 KM1、I12 采用已辨片段，维护本人行动关联、变化和按约复查，漏看不补全。 见 game/memory/experience.add、memory/service.cue、memory/entry。
- [x] 4.24 E3 按 VA1、I12 提交已成外显段与终止，不能交出内部原因。 见 game/action/interaction.prepare、world/disclosure。
- [x] 4.25 E2 按 VA1、I12 替换单项覆盖，依据原事件派生并发片及各段终止。 见 game/world/disclosure、world/world。
- [x] 4.26 B4 按 VA1、I12 消费获准片段，按证据窗口过时，失联后不从动作推断实时状态。 见 game/visibility/sharing。
- [x] 4.27 D3 按 DE1、I13 分开运行目标和终局投入，按责任段交 D4、C2 沿原结论采用。 见 game/command/assessment_entry、action/interaction.participation。
- [x] 4.28 E3 按 IX2、I14 在真实撤出工作中关联合格根、支承和控制，确认后撤旧授权后续，终局查询不代发离场。 见 game/action/extraction、action/interaction.leaving、departed。

## 5. 持有、等待和实际后果在同一点恢复并共同交付

依赖前四组及真实合入的版本组合。重要性在于错误转换会改写选择、消耗或已发生的战场。审阅含各原方原时核对、X4 候选、历史与局间范围。与 X3 线对齐实际父版本，与 G1/G2 对齐阶段，不代办界面或模型。按 I16 整组发布与回退，保留各原件及可读点，不降版覆盖新档。

- [x] 5.1 H1 按 J3R、I15 从 E2 原时片交 contact_proof，保留原材料、真实变换、提交和原回执依据。 见 game/structures/layout_entry.contact_proof、structures/origin。
- [x] 5.2 H2 按 HO1、I15 恢复驱动、回位与下一边界，交 drive_proof，核 E2 原点，人工另核 E3.control_proof，无人不索人工工作票，不借活局重算。 见 game/structures/damage_entry.drive_proof、reconcile、structures/drive.origins。
- [x] 5.3 D1 按 IA1、I15 以 B3 个人原证、原任期、原选择恢复许可和费用。已收权不改历史。 见 game/action/authority_entry._field_origin、_expense_allocations、memory/entry.action_proof。
- [x] 5.4 E3 按 IX1–3、I15 保存、恢复并交 action_proof，接入工作阶段、费用、已付段、原回执、完成和开局空证。 见 game/action/interaction.capture、restore、action/entry.action_proof、_finished。
- [x] 5.5 D2 按 RA3、I15 用原工作重建持有、争用与代次，核真实来源，给 E3 限定证据。未领不得升级为已领。 见 game/action/resource_use.recover_field、action/reservation_entry.action_proof。
- [x] 5.6 E3 按 RC1、I15 核原时许可、接触、控制、费用与撤出状态，重绑相关监听，缺证退候选。 见 game/action/interaction.evidence、action/reservations.listen_field、action/entry.reconcile。
- [x] 5.7 各原方按 RC1、I15 在 X4 候选核对窗口读原证，激活后才用当前资格续办，旧凭据与晚回不能跨实例。 见 game/runtime/session、action/reservation_entry.ready、action/authority_entry.reconcile。
- [x] 5.8 H1 按 I16 迁移原件与世界声明，保留已损状态与旧静态内容，不补造可操作性。 见 game/structures/layout_entry.upgrade_layout、structures/generator.recover。
- [x] 5.9 D1 按 I16 转换旧片，保留 earlier、原签和费用。有据缺席才补空项。 见 game/action/authority_entry.upgrade_action、upgrade_qualification_consumer。
- [x] 5.10 Product 与 X2 按 RC1、I16 登记真实前序组合和拒绝归属，保留原匿名、开局、重开、同场及历史各用途。 见 game/product.BEFORE_FIELD_WORK、persistence/archive。
- [x] 5.11 X4 按 RC1、I16 仅沿声明启用共同版本，失败保旧局，局间不带现场控制、占位和等待。 见 game/runtime/session、product、action/entry.close。
- [x] 5.12 各原方同步正式接入说明、双向交接、模块进度和图谱。列运行入口、实际采用、未接责任与回退点，不把设计当已提供。 见 game/action/README.md、模块概要设计、跨模块交接、两份 HTML 图谱。

- [x] 5.13 H2 按 RC2、I16 保留匿名世界 2 到 3 的中间证及原格式限制，核压力、飞散和热原件后升版。 见 game/structures/damage_entry.import_prior、upgrade_drives、structures/destruction。
- [x] 5.14 E3 按 RC2、I16 识别实际走过的旧媒体升级边，退出宽泛 prior_module 例外。原工作有据才补空项。 见 game/action/entry.upgrade_personal_media、upgrade_interaction、restore_parts。
- [x] 5.15 D2 按 RC2、I16 迁移原世界 3 的预留、争议、代次和原键。集合还原前不按新顺序选批。 见 game/action/reservation_entry.upgrade_reservations、action/resource_use.prior、restore。
- [x] 5.16 B1 按 RC2、I16 从原介质票重交核对依据，保留原形状，恢复不触发发送或释放。 见 game/communication/entry.action_proof、action/reservation_entry.reconcile 的 B1 分支。
- [x] 5.17 E3 按 RC2、I16 将所有原专项和媒体的旧领取交共同恢复，区分历史持有和后段复核。 见 game/action/entry.restore_parts、action/occupancy、action/walking、action/rescue、action/equipment_work、action/followups。
- [x] 5.18 D2 按 RA3、I15–16 同点收全 5.16–17 后重建实际部位、包络、订阅与首个时刻，冲突退候选。 见 game/action/resource_use._restore_space、finish_recovery、traversal/entry.claim_origin。
- [x] 5.19 E2 按 WO2、I15b 交限定 operation_proof，原时反查实际段、原物件和终止，区分真实空中和关节运动。 见 game/world/entry.operation_proof、world/operation_proof.collect、check。
- [x] 5.20 H2 按 HO2、I15b 采用 E2 机构与驱动证据，反查孤驱动和回位边界。 见 game/structures/damage_entry.reconcile、structures/drive.origins。
- [x] 5.21 E5 按 EP2、I15b 采用 E2 原件核工具和无人供能投入，不重扣。 见 game/equipment/entry.reconcile、world/operation_proof._supply、structures/drive.motor_loads。
- [x] 5.22 D1 按 IA2、I15b 核根签名、现场分配与实付，交 D2 限定采用证明。 见 game/action/authority_entry._field_origin、_expense_allocations、action/reservation_entry.action_proof。
- [x] 5.23 E3 按 IX2、I15b 核已成段与停止，交 H2 限定 control_proof。仅主动者核本人工作票。 见 game/action/entry._finished、control_proof、action/interaction.controls。
- [x] 5.24 B3 按 KM2、I15b 给 D1 本人原时材料与采用依据，不能用活局查询恢复。 见 game/memory/entry.action_proof、memory/interaction_evidence、perception/entry.action_proof。
- [x] 5.25 D2 按 RA4、I15b 核 P7 原采用与工具原票，过期材料不重发新权。 见 game/action/reservation_entry.action_proof、action/reservations._recover_field、action/resource_use.finish_recovery。
- [x] 5.26 各原方按 RC2、I15b 在原点比对后处理 C2 同微秒补发边界，暂停可直接保存或终局，不重做动作。 见 game/action/authority_entry.reconcile、action/entry._expense_refs、action/reservation_entry.ready、runtime/session。

## 本地实施记录

五组按原责任和实际采用登记，路径以仓库根目录为准，代码位置省略 .gd。各组及整体审阅的发现、处置、后继影响和回退范围见[独立审阅记录](review.md)。已于 2026-12-25 归档。[正式交接](../../../specs/continuous-action-execution/现场行动交接.md)列明生效版本。后续使用方的接入另列。

## 承诺与采用

| 承诺与条款 | 详细设计用途 | 提供任务与入口 | 消费任务、采用及失败反馈 | 独立完成依据与接入状态 |
| --- | --- | --- | --- | --- |
| HP1、IM1 | I04c | 1.13–15 部位定义、关节条件 | 2.13、4.19、5.18 换手或失支 | G6、H4 已供。D2 按部位领取，E3 实做时复核。 |
| IA2、KM2 | I03c、I04c | 1.16–19、1.21–22 原选择与个人依据 | 2.12、4.16、5.22–25 首裁缺证退 D1 | D2 已在接近和操作首裁采用，D1 与 B3 核原签和采用版本。 |
| RA4、EP2 | I04b | 1.20、2.14–17 原票和资格 | 4.17–18、5.25 换权与实物分离 | 已接双向预留、交还、实物核对与消耗。 |
| HO2、SG2、WO2、EP2 | I10b | 3.13–16、3.18–22 接触、运动、供能 | 3.17、3.23–24、4.20 变化重办 | H2、E5 同点交 E2。G3、E4、D2、E3 采用实际窗口。 |
| KP1、VA1、DE1 | I12–14 | 4.13、4.21–25 感受、公开片和贡献 | 4.11–12、4.26–28 原知情和实际退出 | 已接触感、外显段和实付贡献。 |
| RC2 | I15b–16 | 5.13–17、5.19、5.24 原件和端口 | 5.18、5.20–23、5.25–26 拒绝无依据的转换 | 已接原个人包、原作用、启用和拒绝切换。 |
| IM1、J3R | I01–02 | 1.1–5 方法、contact | 2.3、3.2、4.3 定位不清退原方 | D2、E3 分别定位，按同一原件裁决。 |
| KM1、IA1 | I03 | 1.6–12 原包与工作 | 1.9、4.1–3 授权不足退本人可知部分 | 已接个人授权和失效。协作者须本人答复。 |
| RA1–3、SG1、TP1 | I04–06 | 2.1–8 operation、resources | 2.9–10、4.4、4.7 未得不占，按代重收 | D2 统一收齐、裁决与重建，E3 和 B1 已采用。 |
| IX1–2、EP1 | I07–08 | 1.11–12、3.1、4.1–4 各人工作 | 4.5–9 逐步接续，失支转被动 | 已接现场操作、接近、预授权和专项续接。 |
| HO1、WO1、EP1 | I09–10 | 3.1–7 物件、驱动和确认 | 3.8、4.5–6、4.15 只结已成 | H2、E5 共同提交，E3 按 E2 回执结费与交接。 |
| SG1、TP1 | I11 | 3.5–9 结构与几何 | 3.10–12、4.9 实际前缀和观察 | G3 活动件、E4 可通条件已接，保留已走部分。 |
| IX2–3、KM1、RA3 | I12–14 | 4.10–15 原片、贡献与退出 | 4.11–15 逐方签收和退未成 | 已接本人反馈、岗位披露、责任段、实际离场。 |
| RC1 与各原方 | I15–16 | 5.1–5、5.8–9 原证和转换 | 5.6–7、5.10–12 失败退候选 | 按当前本地 X3/3 之后登记正式组合，X4 共同恢复，失败保旧局。 |

## 后续消费方

| 提供方与用途 | 谁在何时调用 | 结果怎样使用、失败回谁 | 当前状态与后续变更归属 |
| --- | --- | --- | --- |
| C4 选择的原方法、对象、条件、适用人和时效 | C1/C3 提交本人选择 | 本案 D1 核原选择，D2 只用实际资格，过期退原选择方 | 1.10、2.3 接有据选择，C4 后续提供选项，不是签署方 |
| E3.estimates | C4 组织选项 | 只交可知范围，缺证交还观察或搜寻选择 | 1.9 交付，C4 自己接入 |
| 原 B1.message v2 | C1/C3 本人决定提出协作后 | 按本人发送权限投递约定原文，失败由发起人获准查询，不能视作对方同意 | 原渠道沿用，1.17–18 核原件，C1/C3 各自接发信选择 |
| E3.interact、action_status | C1、C3 决定、复查、撤回 | 本人选择后提交。回本人知情，授权过期不续签 | 4.1、4.12 交付，C1/C3 各自接入 |
| B4 可见状态 | A1 等界面、F 系列表现、G1/G2 外部交互 | 展示岗位可知，过期留旧证。草稿不触发动作 | 原展示边界保持，各消费方按自身提案采用 |
| 原选择、工作和效果关联 | 局后研究按已有许可取得 | 不足留未知，不能补造原选择 | 研究线独立决定采用，不授新增读权 |
