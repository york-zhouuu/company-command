# H3 正式版独立审阅与处置

> **U1 正式版规则调整 · 提案待讨论。** [单场战斗与部队延续](../2026-12-24-define-battle-extraction-and-unit-continuity/proposal.md) 取代下文所有与持续地点、战场跨局演进、旧座位继承及按结局名单发资格有关的旧约定。原版说明仅作既有行为与迁移依据。同局保存和历史权限不变。

此前签署限未变范围。下列旧状态不能放行 U1，设计审阅、处置和用户决定见[共同审阅](../2026-12-24-define-battle-extraction-and-unit-continuity/review.md)。

**基线审阅曾阻塞，现按修订版分组实施。** `main@7cd0295` 的产品清单会在部署前遇到必需接口权限不匹配。原 26 项勾选不足以证明 H3 可用。下方基线意见保留原貌，当前代码处置见[正式 Apply 接续](#正式-apply-接续)，本次提交保留阶段回退点，H3 未归档。以下为静态证据，未运行游戏或测试。

[影响分析](impact.md) · [交付修订](detailed-design.md#退回设计后的交付修订) · [任务](tasks.md) · [实施1分工](并行交接.md#与实施1的接续)

## 审阅范围与结论

2026-12-22。四位独立审阅者从新上下文只读审阅原始承诺、当前用途、代码和专用交接。主 Agent 逐项处置。此次为对既有 Apply 的追溯，不能替代将来变更后对实际代码的审阅。

- **初稿** 基于 `7cd0295`。工作区新增 `impact.md` 至“并行分工与写前判断”、`detailed-design.md` 至“必读附件”。调整概要、T-H3、T-H3.2、H3.6、K1/K4/K8/P8 及旧附件中的 X4 分工。任务仍为原勾选版。无本轮游戏代码差异。
- **修订稿** 同一代码基线。影响分析增加首次消费反查，详设增加“退回设计后的交付修订”。更新 W17、E5-H3、H4.12、I.2、H3.11–12、P-H3 及组 1–6 任务和采用表、提案、交接。未提交版 `fix-runtime-dependencies-and-access` 仅为并行约定，不算已采用。
- 代码出处均相对 [game](../../../../game)。除装配拒绝外，下列后果按该前置解除后可到达的代码分析，不主张实战已发生。均为本轮前已有问题，缺乏足够依据判断最初引入轮次。未覆盖运行效果、全部存量档案、H5 真正在途、自主模型发起和画面表现。

| 阶段与组号 | 版本与独立来源 | 范围 | 结论 |
| --- | --- | --- | --- |
| 初稿设计 | `h3_design` | 全六组、十份增量、相应主规格与附件、X4、实施1 R4/R6、真实首次消费 | 阻塞。01–05、08–13 对应的条件与任务需补写 |
| 1 装配和供给 | 初稿，`h3_implementation_123` | 清单、原方权限、G6 冻结、W16/W17、局部范围 | 阻塞。01–04。保留 W16 已有独立处置 |
| 2 车、件、人 | 同上 | E2 账目、H2 返还、E5/H4 受领、固定变化 | 阻塞。03–07、12 |
| 3 作用和用途 | 同上 | 共同储备、局部在途、持续作用、工位和目标 | 阻塞。02–05、08 |
| 4 现场行动 | 初稿，`h3_implementation_456` | 个人决定、预留、开口、救援、作业、撤出 | 阻塞。01、07、09–11、14 |
| 5 主观获知 | 同上 | B2、B3、B4、本人进度和候选供给 | 阻塞。10，不把缺少角色调用记作实现故障 |
| 6 持久与战役 | 同上 | D3/D4、X2、H3、E5、C2、H4 同点证据和再入 | 阻塞。02、11–13 |
| 针对性设计复阅 | 修订稿，`h3_design` | 只复阅前轮设计处置及传播范围。E5 供给、目标冻结、受领与撤收等已有对应方案 | 仍阻塞。04 的曲线首次供应和 13 的跨场先后不足，需明确公共约定内的执行人 |
| 整体交付审阅 | 第 2 版，`h3_whole` | 对照六组、十份增量和正式入口。独立追查中断回执、共同负荷、交证与迁移 | 阻塞。确认 01、03–04、12–13，增加 15–17。未审签实现 |
| 第 3 版设计复阅 | `h3_design` | 仅复阅 04 的 E3 预约曲线、G3 取材、H3 上界与 13 的 H1/H2/H3/E5/H4/C2 部署顺序 | 两项前置已在设计中说明。采纳恢复时在各方恢复完成后才核外部引用的建议 |
| 第 3 版交付意见复阅 | `h3_whole` | 仅复阅 1.10、2.8–2.9、4.9、6.5–6.7、6.14 的设计处置 | 指定意见已进入设计和任务，代码仍阻塞。未覆盖实现改动或运行表现 |

第 3 版仍基于同一提交，新增局部授权与原段结束权、质量与中断处理、限用途证明和迁移，以及连续曲线和跨场出勤的先后。本版的 T-H3、G-H3、E4-H3、I.11 及任务随上述范围修订。复阅后仅补充恢复时点说明、实施1最新盘点边界、文档入口和进度。独立结论只覆盖所列范围，不能推断整份设计或交付通过。

## 发现及处置

每行均采纳。以下为 Apply 之前的 17 项基线。实际处置见文末分组记录。以原方先供给、消费方再采用作为关闭条件。编号为本页审阅索引，与 R/K/P 用途编号分开。

| 编号与性质 | 条款与基线证据 | 触发与后果 | 归属、必须保持和重开范围 |
| --- | --- | --- | --- |
| 01 确定缺陷 | K6、T-H3。[H3 请求](../../../../game/vehicles/entry.gd#L6)、[E5 授权](../../../../game/equipment/entry.gd#L10)、[连接](../../../../game/runtime/assembly.gd#L61) | [清单](../../../../game/product.gd#L16)无条件登记，`session.start` 先连接。H3 申请只给 H4/E3 的 `E5.medical`，将被拒为 `forbidden/H3/E5.medical`，包括无车和恢复 | 1.2、1.6–1.7、4.4。E5 只供工具与耗材，H3 不取医疗与防护。维持 X4 越权拒绝 |
| 02 确定缺陷 | P7。`scenario/entry:25–26`、`resources/entry:19,30–31` 先冻结，[部署](../../../../game/vehicles/service.gd#L31)后改副本 | 旧单键即使可映射，D4/D5 仍拿旧条件，`world/disclosure.fact` 缺证，影响目标结算 | 1.8、2.1、3.5。G6 在真实冻结点转换，部署核车型，D3/D4 分别判任务与结局 |
| 03 确定越界 | W17、K2。[主体列表](../../../../game/vehicles/service.gd#L33)、[读取](../../../../game/spatial/vehicle_contact.gd#L30)、`world/reader:46–93` | H3 常驻取得人员、增援、独立装备的广泛读权，按位置事后筛掉无关对象。未发现凭此已向玩家泄露的直接证据 | 1.4–1.5、1.9。E2/G3 按实际工作限制覆盖，保留 H3 本方固定件 |
| 04 确定遗漏 | G-H3、R2/R6。[区间](../../../../game/vehicles/contact.gd#L63)、`spatial/vehicle_contact:78–110`、`vehicles/service:167–174`、`runtime/agenda:242–279` | 并列和再接触按对象去重，延迟段只在预测终点重取，期间横穿可能遗漏，时限不足被记作停止。`world/portions.progress` 只描述直接后继 | 1.5、1.10、3.1、3.3、3.9、6.1。G3 交首次真实相交，H3 保留未结与分支更正，E2 给受限进度。H5 仍负责车外 |
| 05 条件性阻塞 | R3–R5。[分量](../../../../game/vehicles/contact.gd#L81)、`world/portions:175–187`、`equipment/exposure:90–168`、`runtime/agenda:12–39` | 同刻直达及车内分量分次出现时，先处理的请求可先用储备。新通知的截面不足以证明原来安装与姿态。具体是否改变某次伤亡未知 | 1.4、2.3–2.4、3.1–3.2、3.6。E2 归集同批独立来源并绑定原截面，E5/H4 只受领本份。保留真正后继 |
| 06 条件性阻塞 | R7。`action/falling:126–133`、[返还](../../../../game/vehicles/service.gd#L286)、`action/structural_contact:7–8,36–50` | 已扣建筑份额后只查排期，未追最终回执。若后续拒绝，H3 的 `before_end` 没有该待办 | 2.2、2.6、6.1。由 H3 取回执，保留 H2 的材料裁决，不重复扣减 |
| 07 确定遗漏 | P1、E4-H3、S.11。`vehicles/service:177–203`、`world/world:404–411`、`world/publication:533–545`、`action/occupancy:491–496`、[搬运](../../../../game/action/rescue.gd#L221)、`traversal/conditions:21–27,100–104` | 仅几何变化未要求同组复核。座位和门分属不同部件时，只取座位的通道。装载只看距离和落点不能保证搬运全程可通过 | 2.5、2.7、4.1–4.2、4.5。H3 交变化，G3/E4 核实际门与组合，E3 保留已达段。座位许可交 14 |
| 08 确定偏离与条件缺口 | H3.4、H3.11、H4.12。[持续计算](../../../../game/vehicles/environment.gd#L7)、`structure:59–60,85–97,119–127`、`health/service:320–325` | 期末新增量可按早先开门时间传出，期中隔离也可能丢掉旧量。蠕变按额定承载，投影按剩余承载。无关接触可重结全部压力并发声。另有工位动作未映射时仅因未被禁止就获准的风险 | 1.1、1.11、2.4–2.5、3.4–3.5、3.7–3.8。G6/H4 明确能力，H3 统一承压，按相关段结算 |
| 09 确定遗漏 | I.2、I.6、I.11。`vehicles/intervention:27–33,137–138`、`vehicles/structure:85–97`、[续办](../../../../game/action/equipment_work.gd#L149) | 再次损坏已取消加固，按方法保留的后步仍可跳过失效前置。资源忙退出后原决定无法自动续行 | 4.3–4.4、4.6–4.7。H3 认已成物理成果，E3 续办授权内工作，保留实际消耗。公共释放机制归实施1 R3 |
| 10 确定边界遗漏 | I.3、I.7、P5/P6。`action/equipment_work:45–50,207`、`vehicles/intervention:106–110,144–146`、`world/proposal:149–151`、`action/vehicle_motion:40`、`resources/vehicle_catalog:70–78` | 队首代实际检查者，整队代实际移动者，名单内未同意者可操作任务。候选只按车型和征象筛，缺本人授权依据。尚无自主调用，未推断实际泄露 | 4.3、5.1–5.5。E3 按人限权，H3 交部位与本人材料，保留 B2 注意和 B4 披露权 |
| 11 确定遗漏 | H3.12、I.8。[撤收](../../../../game/vehicles/intervention.gd#L117)、`action/vehicle_motion:29–40`、[结清](../../../../game/command/settlement.gd#L19) | 驾驶员可能不是队首。接收后再移动中断仍留原记录，D4 对接收仅核结果和时间，拖带未核当前有效关联 | 4.4、4.8、6.2。E3 交实际段，H3 交有效交接，D4 按同点判定。受损不等于不能撤出 |
| 12 确定缺陷 | H4.12、P8。`vehicles/environment:119–149`、`health/service:137–150`、`health/checkpoint:46–47`、[核对](../../../../game/health/entry.gd#L38)、`runtime/assembly:164–180` | 车内持续作用进入人员受压表，但 H4 只查 H2 证明。存在有效 H3 段时会拒绝相应保存、终局或恢复候选 | 2.4、6.1、6.5–6.7。H3 供真实证明，H4/E5 分源核对，保留 H2 核对。实施1 R6 只负责公共证据投影 |
| 13 确定遗漏 | P8、T-H3.2。[跨场](../../../../game/vehicles/continuity.gd#L35)、`equipment/continuity:132–134`、`people/body_register:61–77` | 原地留置也清压力和载荷，人员非零持续暴露间隔不能接回。当前拒绝缺证是必要行为，缺失的是有据连续段的交付 | 6.2–6.3、6.8–6.9。按同一间隔和真实去向结清。不得默认痊愈、复制人或静默清除 |
| 14 已认领的外部阻塞 | P3、P4。`action/entry:129`、`occupancy:343`、`world/reader:76` 和[实施1设计](../2026-12-24-fix-runtime-dependencies-and-access/detailed-design.md#r4-车辆条件和运动许可) | 请求超范围遭整次拒读，再按可用处理。无法据此断定实际穿越。主动进出和救援装载都需要正确兑现 | 4.1–4.2 追踪依赖，实施1 R4 唯一实施。此处不再安排第二份开发 |
| 15 确定遗漏 | I.4、I.6、I.9。`world/physical_cut:322–328`、`world/publication:30–51,435–454`、[步骤结算](../../../../game/action/equipment_work.gd#L222)及 `runtime/agenda:338–343` | 中段或末段失去支承时 E2 保留已达位置，撤下消耗和最终处置，但回执含 applied 和 physical.stopped。E3 只认前者，可能推进未成工序或继续排期 | 4.4、4.8–4.9、6.1。E3 按实际停止处理，保留位置和独立损伤。1.10 补 03 收权后必要的原段结束权 |
| 16 确定遗漏 | K5/R7。`vehicles/structure:13–23`、`spatial/structure_sweep:109–126`、`action/falling:59–63,125–133` | 承载按实际关联归集，落地只计车根和自身库存，遗漏固定件等随动重量 | 2.2、2.8、4.2。G3 按现有规则提供，E3 形成同一来源，建筑返量不重复 |
| 17 确定职责偏离 | K6、P8。`vehicles/service:247–260`、`equipment/equipment:153`、`structures/damage_entry:29–40` | 占位另存副本，原件期限引用全局调度。H2 还代 H3 生成空材料分片。可能污染用途修订或迁移，未推定已丢档 | 2.3、2.9、3.5、6.9、6.14。去掉副本，按用途交时限，迁移回原方 |

### 保留与重开

保留 1.3 中 E2 W16 的纯终止、仅转交、余额与守恒处理（`world/portions._allocate/_draft`）。保留 E5 P2 的有状态结果和安装身份、H4 独立伤情与 H2 既有压力证明。原 2.3 同时承诺车内关联，按 05 重开其受影响部分。6.4 随正式交付重开。重开一项表示该承诺仍缺必要部分，不推翻其中所有实现，也不清空别的模块进度。

## 用户决定与交接

- 已确认的 Q1、Q2、Q3 三项 B 继续成立。以上工程偏离不要求玩家重选。本轮已授权分组实施与独立审阅，未归档。
- **Q1 量纲已确认。** 单次有限作用按实际接触及吸收分配一次，总额守恒。烟雾、热害等持续环境强度按每人、每件实际覆盖和在场时长独立受领，由 E5、H4 结算相应防护与后果。同舱增加无关人员或设备不稀释强度。舱内介质本身仍按储量守恒。
- **次序。** 先消除 01 装配冲突。按 02–08 补齐上游和本方局部作用，依次处理 09–11 实际处置、12–13 共同交付。凡改变持久语义，迁移与对应组共同生效。14 按实施1 R4 接续。修订不改变主规格、测试授权或归档状态。
- **设计审阅时的未提交边界。** H3 原变更文档、车辆 README 的状态说明、受影响的增量、任务和审阅记录，H3 的项目交接说明、模块进度和两张图的 H3 数据，以及共享交接中 H3 和 E5/H4 对应引用。实施1 的目录、第一批修复索引以及其他会话工作均由原方持有。没有新增 Git 回退点。

## 正式 Apply 接续

本次阶段提交以 `main@7cd0295` 为基线，保留未结责任。用户已确认 Q1 的有限作用与持续环境强度区分，授权实施。实施1 的持续行动变更处于设计审阅，公共等待与资源释放依赖不在这里重复建设。

| 范围和独立审阅者 | 看到的版本、发现和处置 | 结论 |
| --- | --- | --- |
| 设计增量，h3_design | 第四版初稿，指出预约先后、命中唤醒和收齐受领的前置条件不足，签发材料与外发值需分离。补详设、时序增量和 1.12–1.15。复阅第四版修订确认两项设计阻塞及 K6 前提解决 | 设计增量已复阅，不能替代实现结论 |
| 1A，h3_implementation_456 | K6 v1 初稿，发现资格原因丢失和原段消耗同点争用。E5.energy_due 保留应耗批次，E3 记录失败。首次复阅发现整组草稿会暴露跨方读写权。改为独立值、组键、限次纳入和 E3 本人反馈，名单复制。末次复阅确认已报阻塞清零 | 1.6、1.7 及 4.4 实物部分。未覆盖工序接续及中断。回退需同撤 E3 工作授权、H3 作业、E5 原件三个入口及 K6 条款 |
| 1B，h3_implementation_123 | v4–6 静态审阅。G6 车型与目标、身体映射、X4 分配顺序获认可。E2 改以原投递、实际舱室或射线、收件人和已成立段限权。G3 内部按折点采样，跨层重新进入只保留尚接触令牌。E5/H4 不取得其他令牌。v6 确认这两项关闭。R6 更正续订丢关联、被拒后阻止重提，v7 已改为按有效回执认替代，待复阅 | 1.1、1.8、1.11、1.15 依据分别在 vehicle_catalog.freeze、freeze_targets、G6 发布、agenda._respond。接口修订需共同撤回 E2 分配、签收、H3 与 G3、E3 的区间交付 |
| 2，h3_implementation_456 | v4–7 静态审阅。E2 失挂按实体几何区分 E3/E5。解卡保留前态至 H3._project。退离按原通知、旧挂点、同部位和未加深接触认定，含连续段精度带。主动变化仍受阻。G3 自取当前形变约束供 E3，缺证明确退回。v7 确认原三项关闭 | 2.3、2.5、2.7 的上述部分。回退需同时处理 E3.falling、E2.publication、G3.review 和 H3.projection。2.8 共同质量与 2.6 回执已有代码，持续段、共享储备及存取随 3、6 处理 |
| 3，h3_design | v6 静态审阅。已发现同层余量挪给人体、持续作用防护及分区缺口、上游支承失效未带动子件重排。仍开放 | 3.1–3.9 受影响，不能用接收方已有瞬时防护证明持续防护已交付 |
| 1B 复阅，h3_implementation_123 | v7 复阅更正的拒绝重提与上次关联，已关闭前述问题。E2 的 Fleet、portions.contact、progress 与 G3 的 vehicle_contact 绑定原投递和区间，通知只认原关联。X4 交统一限界及分配前置 | 本次 1.2、1.9、1.10 及区间接口有依据。1.4、1.5、1.12–1.14、1.17 受组 6 的恢复核对约束 |
| 补充设计，h3_implementation_123 | v8 设计复阅。已将 W17 到期原槽续证、K6 安装驱动件、D1 逐人材料与 E5 防护的前置写回，按意见将 1.17–1.19 分列 | 限上述设计，H5、C4 实际采用未覆盖 |
| 3 复阅，h3_design | v9–10。contact.divide 按同一截面共享余额，environment 按舱分开旧存量与新释放，structure.capacity 与 settle_support_changes 一起追支承。E5.media_protection 和 H4._combine 按原暴露重算。五项原阻塞已关闭，3.5 另交组 4 | 2.2、2.6、2.9 的依据在 service._returns、structural_contact.receipt、equipment._use_edge 和 structure；3.7–3.8 与 1.18 的局内处理成立。共同撤回环境、支承、H4 持续段、E5 防护与同刻限界，存档见组 6 |
| 4 非通路部分，h3_implementation_456 | v8–11。E5、D2、E4 和 E3 以安装驱动件、本步实际人和实际物资工作。intervention.method 逐项失效并以原驾驶人核已成移动。physical_cut._compose 撤未成扣料并重算承载，equipment_work.settled 对停止不续排。复阅关闭两项遗留 | 1.16、4.6、4.8–4.9 的局内部分。撤回需保留 physical_cut、E3 现场工序、H3 交接和 D4 settlement 共同边界。4.7 依赖实施1 的持续行动，4.1–2、4.5 另列 |
| 5，h3_implementation_123 初审、h3_design 复阅 | v8–12。五处涉及检查覆盖、震动来源、实动人员、授权与方法范围。intervention、sensory_view、vehicle_motion、authority_entry.vehicle_material、vehicle_catalog 和 equipment_work 共同修正。v11 仍可持过期同任期票接手，v12 按原票和原计划查 active，复阅已关闭 | 1.19、5.1–5.5。回退需同撤 G6、D1、E3、H3 及 E2 感知来源，B4 仍由原方披露。未声称 C4 使用或通用续办完成 |
| 6 同点部分，h3_implementation_123 | v10。指出 H2 人、件原段未双向核，材料分片与排期历史可能不一致，恢复缺曲线原证，联合分配账漏核子项，H4 旧暴露缺防护原值 | 已采纳，均待复阅。另有 6.8–6.13 跨场，不计入本次结论 |
| 6 设计与同点复阅，h3_implementation_123 | v13–17。编辑期间误覆盖的详设及车辆增量已还原，v13 复阅确认原条款和修订保留。v14–16 追到 H2 与 H3 分源核对、E3 在办曲线、H4 防护前值、E2 发行和分配的双向证据。v17 确认原接触与回执代次两个剩余问题关闭 | 6.5、6.7、6.14 有独立依据。`structures/damage_entry`、`vehicles/entry`、`equipment/entry`、`health/entry`、`action/entry.proof`、`world/portions.restore` 和 `runtime/agenda.matches_work` 一起保留。R6 与跨场未覆盖 |
| 4 通路设计与代码，h3_implementation_456 | v15–16 先补接起与腾位时刻。v18 指出六处遗漏。v19 复阅确认卸载先核夹困、组合轮廓、沿途接触与条件受阻的已达段。v20 确认 G3 同点换位、E3.gravity 移动宿主、D2 评估隔离与受阻搬运承托。v21 确认续行票已绑定相同修订和完整计划 | `rescue._lift`、`rescue_motion`、`occupancy`、`spatial/attempt`、`motion`、`basis`、`review` 和 `traversal/conditions` 共同切换。4.1、4.2、4.5 的通行和支承已复阅，R4 资格与实际换人仍待原方 |
| 整体，h3_design | v18 覆盖六组与原 17 项。发现无形原件可能阻断分配，整车位移遗漏旧压力，H2 → H3 同局来源未配对。v20 确认后两项关闭。v21 确认 H2 用途说明、正暴露与混合分区，仍缺真实可计量外形。v22 确认 G6 与 G3 同取实际可测区域，K6 及新增 G6 受限装配未见新增阻塞 | `physical_cut.limit`、`structure_sweep.rest_limit` 与 H2、H3 同点原段共同保留。G6 目录、E5 部署和 `occupied`、G3 量测一起保留。复阅按实际改动及直接影响，其他沿用前轮。**整体未通过**，仍缺实施1 和 X2 的共同交付 |

## 原 17 项当前处置

按基线问题的根因计，12 项在本轮负责范围内已有实现并经独立静态审阅。其余 5 项仍涉及跨方交付。表中“已改”限该项的原问题，并不说明整个模块或跨场链路可用。各行对应上表审阅版本和回退范围。没有运行、测试或模型行为结论。

| 原项 | 当前处置及代码依据 | 后续责任 |
| --- | --- | --- |
| 01 装配权限 | 已改。`vehicles/entry.manifest` 申请 E5.vehicle_supply，`equipment/entry.vehicle_supply` 向 E3 取本步受限资格。H3 不取医疗权限 | 保持 X4 原授权拒绝 |
| 02 目标冻结 | 已改。G6 `freeze_targets` 在目标冻结前转换，`vehicles/service.deploy` 按实际车号复核 | D3、D4 共用原目标，不改玩家公开规则 |
| 03 读取越界 | 已改。E2 `Fleet.fixed/measure/notify` 按固定件、事发范围与原受领约束，撤去 H3 全员读取 | H4、E5 的共同取证投影另见 12 |
| 04 首次相交与在途 | 已改。`vehicle_contact.interval`、`service.bound_interval`、`portions.progress` 处理跨越、原槽续证和后继 | H5 实际续证与车外传播由 H5 采用 |
| 05 共同余量 | 已改。X4 `before_reception`、E2 `portions.contact`、H3 `contact.divide` 与 H4/E5 原受领方用同一截面 | 仅真正后继开新槽 |
| 06 建筑返量 | 已改。`service._collect` 追 `structural_contact.receipt` 至确认，未结不能直接清走 | H2 保有最终材料裁决 |
| 07 变形和通行 | 共同接入中。G3 `review`、`motion` 与 E4 `attempt`、E3 `rescue` 实际采用沿途开口、组合负担、接起和已达位置 | 实施1 R4 与实际换人到位后本变更接 4.1、4.2、4.5 |
| 08 持续危险与工位 | 已改。`environment` 分舱处理旧存量与新增，`structure.capacity` 同源承载，G6 冻结动作，H4 给工位结果，E5 供分人防护。移动失压和空区域见 v22 | 有限量只分一次，同舱烟热按人和件分别计 |
| 09 再损及续办 | 共同接入中。`intervention.method` 按已成步骤和再损复核，`equipment_work` 采用停止结果 | 实施1 持续行动供给后，H3 接公共等待与唤醒，4.4、4.7 保留 |
| 10 实动人与知情 | 已改。`authority_entry.vehicle_material` 按可知材料取候选，`equipment_work.choose` 逐人同意，`sensory_view` 按实际操作人和来源 | C4、C1/C3 自主发起另计 |
| 11 撤收失效 | 已改。E3 `vehicle_motion`、H3 `intervention`、E2 `current_recovery`、D4 `settlement.conclude` 联核人、交接与实际位置 | 终局依据已有，跨场提交见 13 |
| 12 同点存取 | 共同接入中。`H2.verify_loads` 和 `H3.verify_loads` 分源核对，E5、H4 已采用。车辆材料和压力另按原方核对 | 实施1 R6 交限权投影后接 6.6，不能将现有读权当最终接口 |
| 13 跨场演进 | 阻塞。`vehicles/continuity.deploy` 仍有跨场清压力路径，E5 及 C2 仍不能接完整区间 | X2 先交 S2–S6，H3 变更随后实施 E1 间隔、H1/H2、H3、E5、H4、C2 的连续演进与迁移，X2 最后共同发布 |
| 14 车位资格 | 阻塞。实施1 已在 `fix-runtime-dependencies-and-access` R4 认领，原 D2 与 E3 路径不能算新资格 | H3 沿用其供给，不能从可通行推导可以入座 |
| 15 停止后仍推进 | 已改。`physical_cut._compose` 和 `equipment_work.settled` 按实际停止撤未成扣料、工序和续排 | 已达位置保留，4.9 与 4.7 分开 |
| 16 共同质量 | 已改。G3 `structure_sweep.moving_mass` 经 E2 和 G3.carried 供 E3 `falling`，用原运动树计算 | 不另记固定件重量 |
| 17 重复状态与迁移归属 | 已改。E2 保留唯一占位，E5 `_use_edge` 给具体用途时限，H3 `import_prior` 认领材料旧档，H2 退出代写 | 本方迁移有据才受理，跨场旧记录见 13 |

**回退与接续。** 本轮 H3 实现与下列文档共同提交，基线为 `main@7cd0295`。v4–22 为审阅批次，并非 Git 提交。按上表组内共同变更和[操作分工](并行交接.md#同文件按操作接续)区分同文件责任，不整文件回退其他会话。新上游交付后只重开受影响的组，覆盖本次未接的实际消费和整体交付后再判断能否收尾。

### 本次回退点文件归属

以下相对 `game/`，省略 `.gd`。与其他会话相遇的文件只认本轮 H3 对应条款。组间共用的装配、签发、接收和格式必须共同生效。未承诺任一单文件可单独撤回。

| 共同生效范围 | 本次涉及内容 |
| --- | --- |
| 车体与任务 | `vehicles/{entry,service,structure,contact,environment,intervention,continuity}`、`vehicles/README.md`、`command/settlement` |
| 原件、身体和建筑 | `equipment/{entry,equipment,exposure,workshop}`、`health/{entry,service,checkpoint}`、`structures/damage_entry` |
| 内容与运行 | `resources/{entry,equipment_catalog,geometry_catalog,medical_catalog,vehicle_catalog}`、`runtime/agenda` |
| 世界与回执 | `world/{entry,world,reader,physical_cut,portions,projections,publication,sensory_view}` |
| 本人授权、动作和接触 | `action/{authority_entry,entry,equipment_work,falling,occupancy,rescue,rescue_motion,structural_contact,vehicle_motion}` |
| 真实空间与通行 | `spatial/{entry,queries,endpoint,attempt,basis,geometry,motion,review,structure_sweep,vehicle_contact}`、`traversal/{attempt,conditions,geometry}` |

文档限本变更的提案、影响分析、概要和详细设计、增量规格、任务、审阅与交接附件，仓库根目录 `项目交接.md`、`游戏架构图谱.html` 及 `模块概要设计/` 中 `模块概要设计.md`、`跨模块交接.md`、`模块依赖图.html` 的 H3 相关段。无模型或美术研究文件、并行变更目录及其他会话的删除项。

## 统一接续 bd61c45 加工作树

6.6 独立只读 b_attendance 确认 E2 checkpoint_evidence → health/checkpoint、world/load_sources → health/entry.reconcile 按人、原键、介质、起时分别交 H2/H3.verify_loads。同点保存、恢复与结清均采用，空集也核，原 12 在该范围关闭。P8 跨场和 P11 未签。

第四组 h3_implementation_456 首轮确认三项偏离 S.11。施救方和伤员承托根、车体传压和局部位移的坐标、装载失去工位后的停止。沿 4.1、4.2、4.5、4.7 修复。D2 唯一许可，E3 接输入及物理支承，H3 不篡改压力投递。

第四组复阅通过。h3_implementation_456 在 bd61c45 加工作区追到上述三项及第四项停后载荷，另发现移动中装载恢复按新工位重算。E3 rescue 和 rescue_motion 以接起当刻的原宿主、臂力承托与轨迹原点为据，交接复核新团队独立承重，D2.reservations 统一复核，H3.service 与 E3.occupancy 统一空间方向。4.4、4.7 资源释放后按原决定重取。首次复阅仅余首次接触的后果丢失。末轮核 physical_cut、trajectory、publication 与 H2 destruction 共用实到段，保存首次破坏，在已损部件上核后续载荷，确认关闭。未覆盖 P8 或版本共同切换。

6.8 仅时基供给。a2_read 以 bd61c45 加 E1.begin、Campaign.source/confirm/read_for 追至原方取用，初始根、已有点、恢复和重开未发现该范围阻塞。人车件关联时段未签。


6.10 与 X2 2.2 供给通过。h3_implementation_456 对 bd61c45 加工作区独立审阅、定向复阅。H1 layout_entry、site 按原取件依据封存，空地重访保持生成修订。H2 damage_entry 先核对原件，destruction 保存实际接触。首轮发现解除仅存结论，无法排除错误时段和缺失解除。E2 projections.pressure_at 从实际 H2 → E3 投递逐件对齐同效果记录，H2 pressure 按前段起时、负荷、接触面判解除，恢复拒绝无依据的记录及仍有压力的解除。复阅关闭。仅覆盖地点原件和受压依据，不代表 6.11 跨场实际演进或整组启用。

6.2 与 X2 2.1 同步退回一项取舍，见[无持久地点的留车去向](detailed-design.md#无持久地点的留车去向)。属原约定边界，尚未改现行规则。


### 6.2 · U1.3 车辆抵达
见 define-battle-extraction-and-unit-continuity/review.md 修订 5。u1_hull_gear 已复阅并关闭车辆实到与恢复供给问题。全组仍待 E2 原子确认及 E5、D4 按原序采用。


### U1 第二组 · H3 6.2

bd61c45 加 U1 修订 11a。withdraw_c、exit_vp、u1_integral 独立只读复阅见 [U1](../2026-12-24-define-battle-extraction-and-unit-continuity/review.md)。车辆及牵引组按实际到区或真实后方接收形成依据，H3.intervention.handoff 仅交 E3 本组，E2 统一确认并保存最后版本。H3.evacuation 仅在暂停结清给 D4，D4 依 E5.carriers 只向 E5 分发实际固定件的根和保留结论。与 E3 原步骤、E2 原件、D4 分发同退。6.15–17 跨场与 H5 新版共同恢复另计。

## 第四版联合交付 · U1 修订 14

基线 bd61c45 加共享工作树。以下为独立只读审阅与主方处置，未运行测试。

第六组 P8 由 final_assets 独立审阅，跨方由 final_personnel、final_command 审阅。6.1、6.8、6.9 采用 E1 确认的选定父点，H3 按 E2.cabin_balance 恢复原车真实待办。6.3、6.15–17 在 vehicles/continuity、equipment/continuity、action/occupancy 接实收车、原损、固定件与已终止身份，原座位不跨场，新部署按实际席位核准。补齐受损座位、新车登记与旧车不得复发。区域首次受阻的过期重申见 U1 修订 14，final_assets 整体复阅已关闭。6.4 双向交接与图谱同步。

回退边界为本组原方、首次使用、存取声明及 Product 版本。已写第四版的档案保留，不用旧写方覆盖。未新增 Git 提交。本组沿用 [U1 双向协议](../../../../模块概要设计/跨模块交接.md#单场战斗与部队延续)。

## 2026-12-24 正式归档依据

独立只读审阅者 archive_vehicle 按 bd61c45 加共享工作树复审，版本固定在归档前提交 d2f1caf（游戏实现 8a85ebc）。设计与三份交接附件、前五组与第六组共同交付均覆盖。原 07、09、14 随持续行动，12 按限权证据，13 按实收和 P8 关闭。保留真实撤收，不恢复旧战场。 没有阻塞本范围归档的实质遗漏。按第四版共同切换，原方、消费者和版本声明不可分拆回退。保留旧轮次的发现及处置，下游界面、连续播放和自主决策不计为这次接通。未做运行测试。
