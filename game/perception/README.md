# B2 个人感知

[产品规则](../../openspec/specs/personal-perception/spec.md) · [交接总表](../../模块概要设计/跨模块交接.md#观察与察觉) · [运行入口](service.gd)

B2 保存每次出勤中本人实际察觉的片段。近处巨响可以占走注意力。B2 没有停止救援、下令、推断敌我或共享给班长的权限。

**行动反馈。** B2 在本人感知周期收集 D2、E3 的实际反馈。同源连续段可在发出领取记录前合并，保留发生区间和最终生效依据。技术分段不单独触发决定。

**整句语音。** [U8](../visibility/README.md)按 G6 句界与实际时段连续计算注意。听清一句后失去注意，只保留完整一句及实际察觉的声响。缺原始依据不能补字。U11 仅交外界观察，个人经历仍交 B3。

## 运行与写入权

**R2 · 已接入。** [B2 构建](entry.gd)时保留 B2.register v1，B1、E3 只登记阅读关联。等所有模块构建完成，B2.ready 自取 G6.visibility 的规则、E2.surface 的地点解析和 B1.heard v1，构建期已刷新出勤资格，接好后才恢复个人窗口和首次刷新个人记录。缺必要操作拒绝当前候选，无法辨认某处只缺该处资料。

[个人处理](service.gd)只对当次实际察觉的完整语句送回执，再由 [B1](../communication/service.gd) 核原件、任期、权限、时限和已听范围。E2 未给地点仍可听清。B3 取本人个人页。B4 在构建时可领 B2.exterior v1 的 pull、exchanges，领取本身不产生观察或回执。运行中按原授权取得外界材料。读档不重新听一遍，旧实例关闭时释放回调。

| 负责方 | 何时产生，B2 如何采用 | 故障归属 |
| --- | --- | --- |
| [X4 装配](../runtime/assembly.gd) 与 [调度](../runtime/agenda.gd) | 本人出勤时在当前时点安排第一次观察。X1 按模拟微秒推进。同刻任务及其回执结清、G3 同步后交边界和轮次。没有 E2 发布的受阻仍进本轮。B2 只安排最早一次到期。静止、失去意识、恢复和转移均按有效时间处理 | 缺必需资料由原方给出原因。未能结清时保存原轮次和已采用的进度，`Battle.status().settlement_fault` 对运行负责方可见。禁止局内通过故障提示获知隐藏目标 |
| [C2 出勤](../people/attendance.gd)、[G6 冻结内容](../resources/sensory_catalog.gd) | E2 按稳定身份匹配感官档案，B2 核准本次出勤。每个出勤号仅使用一次。接替者另起记录 | 出勤引用、感官版本、姿态和必需表面缺失退原方，不能获得全能默认人 |
| [E3 注意行动](../action/observation.gd)、[H4 和 C5 限制](../people/sensory_limits.gd)、[E5 器材](../equipment/capabilities.gd)、[E1 环境](../scenario/environment.gd) | 从 E2 相应时点取已生效的姿态、方向、负担、功能、环境与支承。受伤、设备故障、换手、解除各由原方发布。设备归属不等于正在使用 | E3 退回无效动作。H4 与 C5 的限制分来源解除。缺介质或曝光依据仅留内部缺口 |
| [E2 局部刺激](../world/README.md#局部刺激给-b2)、[E2 授权](../world/observation.gd) | `stimuli/2` 按整笔提交翻页，实际接触段由 E2 给出。发布进度与已结观察段分存。刺激可晚交，来源可已退场，已关闭的经历不追改 | 只用已领引用和接触段内的原截面申请 G3。缺失不拿当下位置补算 |
| [G3 观察](../spatial/README.md)、[E2 感官投影](../world/sensory_view.gd) | [取样](sampling.gd)按本人视域和变化段查未知表面。已知刺激走单点来源端口。G3 返回样本后，E2 只给实际命中部件的内容与沿途介质。按页续取，原授权内缩短缺口范围和采样间距 | 历史缺口只保留具有依据的正面证据。可恢复错误由 X4 保留原轮次。取消撤权后不得采用旧响应 |
| [D2、E3 本人反馈](../action/README.md#领取与确认-v1) | [B2 收件](inputs.gd)按各方 v1 端口逐页领取。按出勤、原方和分支保存，再逐项确认。等待、受阻、移动、用力、受助和停止可成为身体线索 | 同笔重交幂等，冲突和过期退原方。受理只确认收件。没有实际反馈的后台未决不产生体验 |
| [B2 感官](senses.gd)与[注意](attention.gd) | 先按可达性、遮挡、介质、阈值、分辨能力和同时噪声处理。按发生时段竞争有限注意，强刺激可抢占，相同优先级的独立线索无法全部容纳时不任选赢家 | 注意遗漏与资料缺失分存。识别到的字样可原样交付，器物需有对应特征。误认、主观记忆和取舍分别归其他模块 |

## 内容约定 v1

`Battle.open(content)` 使用原有游戏内容入口。位置和尺寸用米，方向为本人局部单位向量，半角用弧度，时长和时间点为模拟微秒。内容由关卡和素材作者提供。下面字段均在原负责方解释。

- `modules.C2.sensory` 按 `entities.C2[出勤号].identity` 映射到档案键。上岗时匹配，改派岗位不转移既有材料。
- `modules.G6.sensory` 包含 `version = 1`、非空 `revision`、`profiles`、`materials` 和 `skins`。档案按键索引。`eyes` 将每个实际姿态映射为局部眼位 Vector3。`range / precision / spacing / half_angle` 为范围、下发位置精度下限、几何间距、视域半角。`period / turn / hold / recovery` 是正整数，决定主动取样最大间隔、改变观察方向用时、注意保持和恢复。`capacity / capture / mask_ratio` 决定注意预算、触发转移的相对强度、掩蔽比例。`literacy` 为可辨认的技能标签。`scan_load` 由档案规定主动扫视时的额外负担。
- `channels` 按 `light / sound / vibration / body` 声明 `threshold / cost / resolution / detail / integration`。依次表示绝对阈值、注意开销、方向和表观尺寸分辨下限、相对细节阈值及最低有效暴露时长。`integration` 可为零，瞬时事件可通过强刺激转移。`body.feedback` 设定无强度参数的实际动作提示强度。
- `materials[材质键]` 给光、声、震动每米透过比例，范围 0 至 1。`skins` 各项使用与几何相同的 `id / version`，`parts[部件键]` 给出 `material` 和外露 `features`。特征以 `kind / value / size` 描述，可给实体局部 `center / normal`、朝向余弦下限 `facing`、对比度 `contrast`、`resolution / exposure / skill`。支持 `shape / colour / mark / text / opening / edge / landmark / instrument`。器物名由 `requires` 中同一表面可分辨的特征共同支持。局部文字和标志应标明所在位置或独立部件。禁止把阵营或隐藏身份放进外露内容。
- `modules.E1.ambient` 给 `brightness / noise / extinction`。E1 地形的 `environment` 以 `radius` 限定局部影响，亮度相乘、噪声和消光相加。`medium / contact_height` 结合有效支承确定接触，在宿主上用其有效支承段。`E1.environment(id, terrain, conditions, at, previous)` 按代次提交整份区域条件。
- H4、C5 在各自限制项的 `sensory` 交 `gain` 和 `load`。前者按感官或部位给 0 至 1 的系数，后者为非负负担。`conscious / dead` 仅由 H4 生效。E5 的 `equipment[型号].functions[功能].sensory` 按感官给增益，实际携带、功能可用且存量满足 `minimum_stock` 或操作消耗时才使用同通道最强增益。
- 各作用方沿用 E2 刺激格式。`data.intensity` 或 `force` 为实际强度。震动带 `medium`。声响可交 `timbre / rhythm`，B1 语音按 `sentence` 及实际发声时段交付。光可交 `colour / mark`，身体可交 `area / sensation`。未提供的内容不推定。B1 通信原件沿本方权限投递给 B3。

**P11 受限阅读**　[辨认](recognition.gd)按 B2 绑定的 E3 用途领取本次操作范围。实际显示通过 E2 留作用，B2 沿同一轮注意结果给出已辨认片段与个人接触引用。未辨认不交内容。E3 采用后独立确认。B3 与 C5 的个人页不附后台标记，发送方也不能取得阅读范围。操作与授权见 [B1](../communication/README.md)。
- C1、C3 分别声明 `D1.consent` 和 `E3.focus`，以本人的授权依据登记 D1 的批准函数。用 `take("E3.focus",[proof])` 经[行动入口](../action/entry.gd)取得本人的请求函数，传 `id, intent, previous`。`intent.duration` 必填，可给 `direction / sense / ignore / scan`。E3 按转向用时提交实际关注，不支持对象编号锁定。受阻不取消已有任务。自主选择由调用方实现。`E3.attention` 仅标识 E3 内部的调度工作与保存分片。

## 个人交付 v1

[B2 入口](entry.gd) 提供 `B2.personal`。消费方按实际出勤批准本人，给出当前 `run`、`observer` 和实际任期，调用 `take("B2.personal",[proof,1])`。每次操作复查原依据与当前运行。授权失败不披露他人是否存在。同用途重签撤回旧端。以下操作由[交付端口](delivery.gd)提供。

| 消费方 | 公开操作与结果 | 采用情况 |
| --- | --- | --- |
| B3 | `progress()` 取得当前不透明游标。`take(cursor, through, limit)` 给已开放时刻及正页限。成功返回 `items / next / version`。片段含 `id / link / from / to / formed / available / sense / source / location / features / resolution / limits`。相对位置按自身坐标和误差读取。`clear_sightlines` 仅指已直接看到的采样点之间的视线，不能断定整间房无人 | 已接入。[B3](../memory/sources.gd) 采用个人页后独立形成认识和回忆。C4 只从 B3 取个人空间材料，再使用 E4 个人端 |
| C5 | 独立调用上述进度与领取。只交亲历 `kind / degree`、时段、开放时间和个人 `id / link`。`link` 关联本人的观察与亲历，同一经历的后续理解不能再算一次冲击 | 已提供。C5 已能交限制，亲历的采用与持续影响计算待 C5 |
| B3、C5 | 只有持久采用连续整页后才能 `confirm(cursor, next)`。空页不推进。未确认页从原游标重领，重复确认返回 `duplicate`。越界、跳页、错版、过期和页限过小分别退回 `invalid_range / invalid_cursor / unsupported_version / obsolete / outstanding_page` | 无消费者时分人保留。重绑后从本用途未确认处继续，不返回已确认内容。正式提升版本须保留旧版积压或拒绝不兼容切换 |
| D3 | `submit(record)` 给 `version / branch / root / effect / ref / seq / from / to / medium`，只承认可证的 `touch` 或 `light` 接触。`response(branch)` 询问本次提交。`pending` 时由原方留存再提交，`accepted / duplicate` 只确认受理。`conflict / forbidden / expired` 退原方处理 | 已提供，真实签收和调用由 D3 实现。任务完成本身不能创设感官事实 |

## 保存与封存

X2 的共同检查点包含 `personal-perception/2`，世界依据使用 E2 的 `world/4`。旧 `/1` 固定联系由本人窗口重新核原时点与原位置。未结联系只保存引用、流和区间，按当时历史重开，不重做注意判断。退岗保留已得联系，禁止重新取样。运行句柄、读权、查询端口和回调不持久化。按人保存已领提交、未结观察起点、实际接触、反馈、注意投入与恢复期限、下次到期、未确认页及历史。恢复时核对时间、档案、在岗范围、原接触及调度，重新领取开放窗口的依据和权限。暂停期间不前进。

只有原调度明确早于结清观察、同时缺少 B2 和 E3 注意状态，且原内容与世界历史满足现行要求，才可从存档边界开始观察。缺少依据、版本不兼容或新档缺件拒绝切换。原局和原文件不变。

`Battle.perception_history()` 在 `finished / history` 提供封存副本，其他阶段禁止。按出勤分别记录接触和观察覆盖、缺口、感官限制、注意遗漏、实际片段、来源与采用进度。局中审批、角色上下文和玩家视角都不使用此入口。结束对局不替未完成的观察追加结果。

## P12 检查征象

[救援执行](../action/rescue.gd)在实际检查步完成时向指定检查人提交个人刺激。只允许把本次部位可能察觉的特征按 [身体通道分辨](senses.gd) 纳入个人注意。共同参与搬运不能取得他人的检查结果。原始伤情和实际死亡不进入检查答复。见 [H4](../health/README.md)。

### P10a 移动征象

[H5 经过与相遇](../projectiles/README.md)共用 B2 的 E2.observation 授权。B2 交实际出勤的感受半径和眼位，暂停撤读口不撤出勤。stimuli/2 的匿名 flow 只在 B2 内合并连续覆盖。射线原片与个人经历关联分开，连续强刺激不会因共同边界数增加而重复交 C5。实际观察失败不前移已计进度。R6 保留出勤、眼位、实际环境改变、原时刻取源和连续窗口。

## R6 工作区接入

[出勤](observers.gd)先用 E2.senses v2 逐序核准。对原运动起点只读重建，缺证不能报成无人。[观察](sampling.gd)按 E2.observation v2 交原段或原刺激，G3 由 E2 内部取页。固定源先按感受精度取整，移动与相遇取该刻位移，烟幕在实际射线上计算一次。未结缺证不推进，已关传播缺口不改写过去。

[感受精度](sensitivity.gd)统一限定样本与地点误差。B2 保留注意、辨认和整句回执。E2.surface v2 沿就绪入口结算本人本批样本，不能自填命中、改变精度或跨批引用。历史只留不可操作的记录。继续使用原联系和累计，不为分页另开一次注意机会。H5 P11 承接未结分片迁移。

[交火目击](exterior.gd)只按同一人、同一注意时段内实际辨清的个体和闪光配对。若观察者和目标一同移动，局部特征相同的曝光仍合并计时，但每段用当时的观察位置还原。所有方向一起判定，双方必须唯一，并与 E2 确认的操作者相符。后续观察和共享窗口过期不改写当时的交火。配对依据只保留到本批结算。

[共同切换及并行归属](../../openspec/changes/archive/2026-12-24-fix-runtime-dependencies-and-access/tasks.md#r6-实施依据) · [跨模块交接](../../模块概要设计/跨模块交接.md#x4-归档后第一批修复)
