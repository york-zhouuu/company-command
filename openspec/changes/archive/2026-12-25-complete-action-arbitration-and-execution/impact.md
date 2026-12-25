# D2、E3 正式版影响分析与部位、预留修复

## 起点与范围

基线 main 37e175f，包含已归档的任职、本人处理和责任段 U1–12。已按 B、A、A 授权实施。实际进度见任务和独立审阅。目标是交付[两项模块职责](../../../../模块概要设计/模块概要设计.md#d2-行动裁决)及[现有动作尚缺的结果](../../../../模块概要设计/模块概要设计.md#e3-行动执行)。先从玩家能否继续委派、个人能否据实调整、世界能否保留已做部分倒查。沿用[项目原则](../../../../HudaMarkdown.md)、[CA1–7](../../../specs/continuous-action-execution/接入记录.md)、[任职交接](../../../specs/duty-evidence/组织与任务交接.md)、[单场离场](../../../specs/battle-extraction/spec.md)。下文 I01–I16 对应[详细设计](detailed-design.md)，J、P、U 仍使用各原案编号。

## 现有依赖

| 用途与原承诺 | 首次使用方与实际位置 | 提供方、写入方与来源 | 现有成立条件与隐含依赖 | 改动可能影响的行为 |
| --- | --- | --- | --- | --- |
| I01、I03 个人能想到且有权做什么 | [D1.decision](../../../../game/action/authority_entry.gd) 与 [Consent._submit](../../../../game/action/consent.gd) 核本人、工序、协作名单和期限 | C2 任期和专业，D5 生效段，B3 本人材料，G6.method_terms v2 | [冻结方法](../../../../game/resources/action_methods.gd)现枚举 motion、walk、rescue、equipment、vehicle。没有建筑操作。已有主体推导和原证核对不能从新名字自然获得 | 私自扩展种类会漏掉角色限制、工具费用、旧档验证或给猜测的实体号授信 |
| I02 部位对应 J3 | [H1.3、H1.8–9](../../../specs/building-generation/spec.md)和[原交接](../../../specs/building-generation/接入记录.md)要求 D2、E3 两端可定位 | [Blueprint._portal](../../../../game/structures/blueprint.gd)生成框、扇、区域、初姿与开口。[Origin.contact](../../../../game/structures/origin.gd)核侧别、点与当前截面 | [H1 manifest](../../../../game/structures/layout_entry.gd)只交 structure 给 H2。[D2](../../../../game/action/reservation_entry.gd)、[E3](../../../../game/action/entry.gd)均未领取 H1 接触用途。原函数在原区域查点，优先破口，不能证明手碰到的是转动后的把手 | **F01 已证实的原交付缺口**。文档写已绑定，正式入口无此能力。缺口来自哪次迁移尚不能确定。不能用整栋查图补救 |
| I04–06 占用与争用 CA3 | [Reservations.resources、adjudicate](../../../../game/action/reservations.gd)和[D2 用途表](../../../../game/action/reservation_entry.gd) | [ResourceUse](../../../../game/action/resource_use.gd)收同轮候选、排除不合资格者、核预算和组容量，按代释放 | 资源按键合并，现有入口白名单无现场交互。units 对同键后写覆盖，不能直接拼接所需份额。物理重叠未必同键。不能据此断言现有请求已丢份额 | 两侧同一物件、相邻不同物件共用的站位、同一只手的电台与操作都要裁。步行、救援和移动中人员不能被预留挪走 |
| I07–08 真实进展 CA4–6 | [E3.mount、ready、curves](../../../../game/action/entry.gd)接各分工。[步行](../../../../game/action/walking.gd)由 D1 核已选路线 | E3 保留阶段，D1 持意图与费用，D2 持占用，E2 发布实际结果 | 已有 walk 只为本人，不能当操作目标授权。协作[救援运动](../../../../game/action/rescue_motion.gd)已由引擎从目标生成。当前无操作活动件的方法、进展和交接 | 中途失能、替换任职、物件改变和已付部分要有不同结果。不得重开救援旧案恢复调用者造轨迹 |
| I09–10 动与坏应有一个结果 | [物理结清](../../../../game/world/physical_cut.gd)用 H2.forecast、travel、evaluate，E2 确认后 adopt | [H1._provider](../../../../game/structures/layout_entry.gd)限定建筑 passage 由 H2，车辆由 H3。[H2](../../../../game/structures/destruction.gd)预测空中构件，按事发原件结清 | [Consequences](../../../../game/structures/consequences.gd)把离开蓝图姿态的扇视为打开且不再可操作。原逻辑用于损坏。引入普通转动后同一条件不再充分 | **F02 条件性冲突**。沿旧判断会把正常半开判作破坏。若同时把扇加入 E3.curves 和 H2 路径，会出现两个相斥运动来源 |
| I06、I11 通行与影响范围 | [G3](../../../../game/spatial/entry.gd)接 E3.curves 和 E2.flight_basis，[E4](../../../../game/traversal/entry.gd)分真实扫掠、评估和个人规划 | [Conditions](../../../../game/traversal/conditions.gd)从指定 resource 取非车辆限制，_opening 分支专门处理车体 aperture | 不能把车体分支当建筑入口。门扇、墙上新洞、舱口和已知路线不同。仅传 open 不能推导队形净空 | 步行、抬担架、牵引、观察、在途相交必须消费同一截面。不能用后台真实候选给 C4 补全地图 |
| I12–13 结果、本人获知、绩效 | [E3.action_status、participation](../../../../game/action/entry.gd)、[个人反馈](../../../../game/action/personal_feedback.gd)、[D3](../../../../game/command/assessment.gd) | B2 负责识别，B3 保留本人来源，D3 取实际参与及有效段，D4 汇总，B4 依披露 | 已有 U15 关联与逐方签收，动作状态不等于本人已知。新工作需要接入关联、外显和贡献 | 没开成不等于已知被何人顶住。到达、命令完成与实际开门不是一个事实 |
| I14–16 撤离、存取与重开 | [E3 离场](../../../../game/action/extraction.gd)、[D1 原证](../../../../game/action/authority_entry.gd)、[X2](../../../../game/persistence/archive.gd) | X4 按声明准备和调度。E2 持原点，原方各自证明。X2 按[产品登记](../../../../game/product.gd)逐步转换整组 | E3 已有片版 2，D1 已有任职迁移。G6 准备于开局，H1.mount 才建立 permit。运行态 contact 不能在读档阶段调用 | 若仅恢复工作不恢复占用、原地区域或回执会重复扣费、重复生效或无法释放。单场终止不跨场携带建筑 |

### 补查原承诺与交叉影响

- **F03 已有工具预留承诺未接通**。[EW.2–3](../../../specs/equipment-fieldwork/spec.md) 和 CA3 允许自愿转移尚未使用的个人预留。[Consent._reserve](../../../../game/action/consent.gd) 和 [Reservations](../../../../game/action/reservations.gd) 目前按座位进出、容量及通道构造，器材作业仅办理实际使用。把工具包装成座位会让预留改变携带与入座。由 IA1、RA4、EP1 共同修复，保持原实物交接。
- **F04 已有预留裁前遗漏**。Reservations._apply_for 的 eligible 检查同意、原位和预算，实际通路在 prepare 才判。两人申请同一位置，一人当下已不具备必需通路，仍可能让可用者一起落选。按 CA3.4 在裁前移除无资格者，提交仍重核。无需接近条件的单纯预留不新增行走要求。F03、F04 现状有源码依据，不能确定最早引入批次。
- **F02 扩及几何与承载**。[Fracture.openings](../../../../game/structures/fracture.gd) 按原位减材料，[Frame.connections](../../../../game/structures/frame.gd) 跳过空中件，[Destruction.evaluate](../../../../game/structures/destruction.gd) 据此卸挂。三条均须区分关节运动。Blueprint.aperture 只有空节点，G3 的 S.SPACE 不含 passage。[普通空间查询](../../../../game/spatial/attempt.gd)没有 H2 曲线，[世界发布](../../../../game/world/publication.gd)先审移动再合并物理，需同时替换相应的旧静止判断。
- **不能从旧入口直接推得的新用途**。旧 [walk](../../../../game/action/walking.gd) 接本人新提交，[D5](../../../../game/command/orders.gd) 约束精确工作号，[B1 原文](../../../../game/communication/records.gd) 不证明对方签了整个计划。D3 [终局贡献](../../../../game/command/assessment_entry.gd) 仅取得已结费用和责任段。下文按原方拆开组合签署、真实取得和履责。原 [世界回执](../../../../game/world/world.gd) 的 stopped 判定不适用于既有实付又停止的操作，不能据此放宽其他旧用途。

## 保留、删除与补齐

| 原有行为或缺口 | 必须保持的后果 | 退出的实现、规格与接线 | 新承接方和必要前置 | 不应受影响的模块 |
| --- | --- | --- | --- | --- |
| F01，H1 原件与局部操作 | 已定位的点能按当时实际部位查对应，缺依据、歧义可区分 | 移除旧 contact 的静态点匹配、破口优先及失实的已签发说明。无仍在使用的外部旧调用需要兼容。保留 material_use、支承计算 | H1 经 E2 局部事实与 H2 当前姿态派生受限匹配。先有 I01–02 才能发起 I04、I07 | H1 生成选择、B4 获准观察与 H2 原件查询不改权 |
| F02，建筑受控运动 | 破口仍随损害开闭，断裂的构件仍真实下落 | 撤下单凭 frame 不同判脱落的分支。替换 H2 的相关运动合并与开口派生，不保留两个开放判据 | H2 统一合并，E3 只提议普通操作。G3 取同一运动，E4 判实际可通行 | H3 舱门仍由 [Intervention](../../../../game/vehicles/intervention.gd)处理。H5 不参与操作取舍 |
| 资源与执行 | 原裁决同批、代次、相容、末段兑现及费用上限继续有效 | 保留独立可用的 ResourceUse 选批、签收、释放。替换不能表达同一物件及几何争用的需求整理与候选筛选部分，按统一要求重写，无门专用队列 | D2 处理 I04–06。E3 在正式入口新增 I07–08，复用现有时间、签收机制 | B1 媒体重试、B3 私注、C2 文书、D5 责任、E5 物资账均不转移 |
| 旧专项与恢复 | 旧世界的已成效果、原票、支承和历史仍可解释 | 不启用 [structural_contact](../../../../game/action/structural_contact.gd) 旧提交路径。保留 import_prior 对旧空片的取证。移除有关旧限制或专用接线时按 [I16](detailed-design.md) 一次切换 | 旧承诺 CA1–7、J3、P3、P4 继续。仅在原方增加有实际用途的增量 | 既有释放、持续照护、车辆、人员档案和战役分支不重算 |

有形物件按权属分流。[E5 目录](../../../../game/resources/equipment_catalog.gd)与[现场作业](../../../../game/equipment/workshop.gd)已有携带、交付、放下、安装、消耗、操作与发出。设备、可搬实物、箱具仍由该入口改变持有和功能。普通交互不得绕开 E5 改物品，不能把 H3 舱门套入建筑写权。具体组合与执行全表见详细设计。其余修复见[双向交接](../../../../模块概要设计/跨模块交接.md#修复与规则调整)，不得因旧记录尚写待接就重复承接已发布能力。

## 并行分工与写前判断

依据本项目会话最近进展、工作区未提交范围及其实际文档。审阅和设计期间可能继续变动。未直接看到的分支不作完成推断。

| 会话和基线 | 重合与影响 | 衔接条件和分工 |
| --- | --- | --- |
| 实施1，[G1/G2](../../define-player-input-and-scene-lifecycle/impact.md) 已完成概要，仍有取舍待定 | 中。暂停拟令、地图选点、切槽、重开和离场，G6、E1、X4、B4 与本案有共同使用方 | 该线交外部输入与场景，保留其选局、偏好和画面。暂停不发实际操作，草稿坐标不能换成物件凭据。只沿 A1 → D5、D1、B1，切换时撤旧票。GI05 的 B4 已知点草稿许可和 GS04 的 E1 环境权限仍归原线。无需等待界面，I14、I16 共同查阶段与存取 |
| 模型线，[决策留存](../../preserve-decision-continuity-on-restore/proposal.md)及[GPU/ANE](../../extend-x3-gpu-ane-scheduling/tasks.md) | 高。[决策留存](../../preserve-decision-continuity-on-restore/review.md)和[双路调度](../../extend-x3-gpu-ane-scheduling/review.md)已有本地实现，双路整体静态审阅记录已通过。B3、G6.model_bundle、product 和 archive 仍有未提交改动。主线仅含 U12 后基线，不能把工作树当已合入 | 模型线持有模型清单、排队和原答，I01 只动方法资源。I03 不把返回或领取视为采纳。当前工作树已有 BEFORE_DECISION_RESTORE 与 BEFORE_DUAL 两条 X3 前序。I16 按实际合入顺序先锁版本组合再登记。共用 product.gd、资源入口和恢复文件必须逐段合并 |
| [持续训练](../../establish-system1-continuous-training/design.md) A–F，独立研究 | 低到中。C、E 需要动作来源、本人反馈、实际后果，不能凭事后结果补选择 | 本案提供工作及原效果可关联身份。扩展留存、局后权限和采用由原案承接，不为研究另做运行通路 |
| 全面审阅会话，原 [X2 第四版](../../../specs/unit-continuity/第四版接入.md)；既有 [联合行为](../../fix-joint-action-authority/tasks.md)、[未结清发布](../../fix-unsettled-publication/tasks.md)、[玩家可知](../../define-player-visibility/tasks.md) | 旧审阅针对原版，不替代本案结论。共用暂停、在途和披露规定。未看到并行重做 D2、E3 的活动提案 | 以主规格与实际代码为准。只补 I12–16 新用途，保持原授权、旧档和已发反馈。R3–5 以 CA 归档为准 |

**共同时间边界**。保持实际 D2.assign → X3.results → E3.extraction → D4.goals 顺序。X3 返回结果不能倒插刚结束的裁决轮。只有本人实际采用且授权仍有效时才进入下一可办轮。原局切换尚未确定时，两局的原工作与领取权严格分开，候选失败不得提前清掉原局的等待或支承。G1/G2 的失焦、确认切换时机由原会话决定，本案只按 X4 已生效阶段办理。

共享编辑面为跨模块索引、概要入口、项目交接。只增本案段落，保护模型和客户端会话的同文件改动。Apply 前、共用声明提交前和共同切换前重读各线同名条款、实际提交与未提交差异。若改变了公共时序、授权或存取语义，受影响组退回设计。其他用途可独立推进。
