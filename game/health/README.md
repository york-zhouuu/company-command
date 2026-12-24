# H4 人员伤亡与救援

[产品规格](../../openspec/specs/personnel-casualties-and-rescue/spec.md) · [执行规格](../../openspec/specs/rescue-execution/spec.md) · [双方交接](../../模块概要设计/跨模块交接.md#人员伤亡与救援) · [交付和采用](../../openspec/specs/personnel-casualties-and-rescue/接入记录.md#下游接入表)

伤员能否继续执行任务取决于他现在需要哪些功能，其他人知道多少取决于实际接触、观察和传达。H4 可以确认死亡，角色可能只知道对方没有回应。实际作用可以直接造成不可逆死亡。引擎不给每个人保证一段抢救时间。

## 身体与出勤

[H4 出勤登记](deployment.gd)从 C2 的本场安排和 X2 已选父点的 `people` 原件取得稳定身份、身体定义、已成伤势及进度。新部署按明确间隔演进后退回不适任者。同局恢复核原引用，未到场的增援仍按实际到达时刻确定状态。

[医疗内容](../resources/medical_catalog.gd)读取 `modules.G6.medical` 的 version、bodies、methods。角色、装备和方法内容分别提供，全局没有固定角色和装备清单。游戏量纲只用于本作。

| 内容 | 来源与生效 |
| --- | --- |
| 身体范围 | 每种姿态以 poses 中的局部区域盒覆盖 zones。G3 按事发朝向和位置换算，体积接触按交集分配。点接触只接受 tolerance 内的区域。长度用米，时间用模拟微秒，速率按秒 |
| 区域规则 | capacity 限定单份局部吸收。impact、pressure 把实际作用和持续压力转换为局部变化。loss、heal 决定持续损失和照护后恢复。disable 影响功能，vital 区域达到 critical 可立即致死。gravity 用于失支运动 |
| 全身规则 | effort_limit、faint、fatal 分别控制高负担动作、意识和终态。停止持续损失、解除压迫后才按 recover 逐步恢复。已有损伤保留原份额、时刻与累计变化 |
| 功能 | functions 的每个方法是一组可替代的部位组合。组合内的部位都可用，该组合才成立。strenuous 标识高负担动作。gain 表示局部感官衰减。每个动作只使用自己依赖的功能。C5 独立维护心理影响 |
| 信息 | sensation 产生个人身体刺激，external 提供实际外部通道的半径和表现，signs 提供检查可得的 bleeding、injury、unresponsive 等征象。每个征象含 value 和可选 minimum，只有感官分辨能力允许时才进入注意竞争 |

## 由来源到身体

1. [H2 P4](../structures/pressure.gd)按构件及接触对象分别交瞬时撞击、持续承压和解除。支承失效只通知 [E3](../action/falling.gd)处理后续位移。落地需要 G3 的实际接触。旧压力按原分担结到本时刻，新的分担从该时刻起有效。
2. H3、H5 通过 [W15 分配入口](../world/portions.gd)按已确认效果和输出槽提交。总额、计量单位、委派方与截止来自 E2 原始效果。子项仅声明作用目标及实际接触，不接受自报总额或 processed 列表。按[操作说明](../equipment/README.md#w15-作用分配和护具)从当前份额取回执和可续余额。
3. [E2 投递](../world/publication.gd)在发布时附效果、根、贡献、投递序位和时刻。H4 通过 [delivered](../world/reader.gd)按主体取事发依据。[G3](../spatial/body_contact.gd)量接触，[E5](../equipment/exposure.gd)只处理事发时携带且实际佩戴、覆盖相应区域、功能仍可用的装备。按 order、装备键排序，仅在 W15 确认同一接触、实际原件、代次、部位和在位范围时跳过已处理部分。穿戴层和直接接触对同一余量按需求比例分担。E5 的 protection 声明覆盖 zones、可用 function、capacity、fraction 和 order。已耗能量随原件保存。
4. [H4](service.gd)按同轮、同人收齐发生依据。先结算原时段，再合并实际撞击、已完成处置和压力变化。E2 对一个人的身体、功能、防护耗损、签收及可感反馈共同确认。回执仅交已用、终止、可继续量、有效出口、已处理层和确认依据。有余量却没有出口时按本地终止记录。缺证保留待领，禁止当作未受伤。
5. [身体演进](body.gd)从上次有效锚点推进至下一临界点或新事实。所有限期由 [X4](../runtime/agenda.gd)在观察前结清。暂停、查看档案和无关唤醒不增加伤情。确认死亡撤回主动权限，尸体、随身物和位置仍留在世界里。C2、D1、D3、D4 取得各自用途的结果，不接收完整身体。

## 主动救援

[执行入口](../action/rescue.gd)由 E3 按正式用途交付。C4 订阅 H4 获得 options，参数仅为已知 signs、skills、tools 与 allowed。候选和需进一步查明的条件不查询真实伤情。C1/C3 订阅 `E3.rescue`，凭本人 proof 换取本出勤有效的调用入口。凭据签发方返回 observer、term、until、known。对象必须在签发方确认的已知范围内。

- 调用给出操作、行动号、修订、计划。agree 提交个人同意，progress 取本人进度，pause 和 cancel 停止，resume 和 handover 用新修订重新取得各人授权。计划给出 version、team、patient、zone、method、until、按功能指定实物的 tools，可附 duty、examiner、receiver、运动或接收资料。同一修订下所有主动人员同意同一安排才开始。自救时本人在 team 中。被抬者无须投票。主动扶行时参加者须签字。
- 方法给出 people、resources、reach、steps 和可选资格 skill、转手条件 transferable、共同进度 shared_progress。每步给出 op、duration、可续条件 resume，可附 tool、cost 与 charge。拆用或投入可用独立 prepare 步，start 扣已实际拆用的部分，finish 在步骤达成时扣。保持步骤 support 用 strength 和 hold，手工维持中断只终止后续作用。dress、recover 管已发生的处理。检查可按部位拆为多个 inspect 步，只有实际检查者取得该步征象。
- [D1](../action/consent.gd)复核本人任期和任务限制。[D2](../action/resource_use.gd)在同一张占用表内管理通信、查阅和救援依赖的身体功能、实物、部位与支点。每人可以拒绝或停止。未取得条件不派工。已耗物资和已走前段不能撤回。
- clear 对触及的 obstacle 和 region 交真实清移作用，解除要等 H2。move 使用方法的 movement、carry 与计划 motion。paths 分别声明每个主体以步骤开始为零点的轨迹，给出 formation 和 direction。E4 复核实际前段，G3 量净空，受助者仍有几何和质量。悬抬时随身负担只分给承载者一次。load、unload 以 slot、target 和入座 token 取得真实支承。放手后若失支，由 E3 继续推进。
- handover 和 evacuate 要求实际接手者参与并有权限。撤至后方须进入内容指定的 destination.area。进入后方仍按本局时间演进。已耗用实物并正式移交的 aftercare 按 strength 和 duration 继续。交接不转移个人记忆，不自动确认任务成功。

## 存取与版本

[共同边界](../health/checkpoint.gd)以 H4 声明 3、W14 投递及 W15 分配第 1 版、H2 保存格式 3、救援和检查第 1 版为准。进入新实例时重发局内权限，恢复未完步骤、已用实物、位置、持续接触、下一临界点和个人领取进度。旧版只有无人员事实、无未决身体工作、无持续接触且历史完整时才允许无损升级。无法确定时保留旧档和原局。

[U1 战后登记](../runtime/README.md#u1-结束指挥)按真实死亡、简化撤离阵亡和待救治区分。D4 只判一次。

## R6 工作区接入

H4.protection_batch v2 只接 E5 的本组防护。运行中经 E2.protection_receipt v1 核真实效果、完整人员、原截面及贡献键，全部通过后逐人确认，旧批重领不触动新伤。同点通过 E2.evidence v2 核本人原医疗贡献、修订和持续段。建筑与车内按各自原键双向核，直接外场经 P11b 在 [H4](entry.gd) 按 E2.exterior v1 对原信、原医疗提交和防护前输入。私有片 4 只在没有直接受领历史时接旧 3。给 H5 的 flight_match v1 只含匿名段、介质和起点，含空集。缺证退存取方。

[共同切换及并行归属](../../openspec/changes/archive/2026-12-24-fix-runtime-dependencies-and-access/tasks.md#r6-实施依据) · [跨模块交接](../../模块概要设计/跨模块交接.md#x4-归档后第一批修复)

## P11d 终局承接

[身体出局副本](deployment.gd)按交接时刻保留伤情，停止场内输入。实际离场后原伤继续演进，失踪期间封存，归队按揭示点续算。


## U1 离场截止

H4 按最后在场的原伤和支承计至实际交接时刻，停止现场压力和无实收依据的辅助，按原伤继续推算到期时刻。服务从原件重建到期工作，结清按同一演进给 D4 真实结果。离场后仍可能因原伤死亡，禁止再次计算现场作用。见[原件与同点恢复](../world/README.md#u1-实际离场)。

## U1 第四版联合交接

H4 v5 按稳定人员号读取 modules.H4.rear_care 数组。逐项给唯一 source 和距开局 before_us，限制在 E1 间隔和原件有效期内。released 表示解除待照护，实际处理须给 G6 的 method、step、zone，只承认已成 dress 或 recover。无记录不自动治好。H4 交实际出勤条件，C2 排除缺席者，必需岗位空缺退候选。

[双方用途、失败和恢复边界](../../模块概要设计/跨模块交接.md#单场战斗与部队延续)
