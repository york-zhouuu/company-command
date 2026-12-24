# 变更影响

> 2026-12-24 已归档。本文保留各轮设计与分工。当前实现及取代的约定见[归档依据](review.md)和[第四版正式交接](../../../specs/unit-continuity/第四版接入.md)。

> **U1 正式版规则调整 · 已确认并接入第四版。** [单场战斗与部队延续](../2026-12-24-define-battle-extraction-and-unit-continuity/proposal.md) 取代下文所有与持续地点、战场跨局演进、旧座位继承及按结局名单发资格有关的旧约定。原版说明仅作既有行为与迁移依据。同局保存和历史权限不变。

Campaign.confirm、_group、read_for、accept、_read、prepare 与 Product 的必交声明移除 place 及异地引用。旧册只由原版读者解释。C2.seal 改用实际离场材料，取消按原因名单。

**U1.5B 规则调整。** [影响链](../2026-12-24-define-battle-extraction-and-unit-continuity/impact.md#修订-3--q2-已选-b)。缺席者不进入部署读取。父点私有结论只用于直属后继结清，X2 2.18–19 及 3.8 须分开各原方读取与公开结果。不能从档案是否存在或回放详情推断最终去向。

[正式版提案](proposal.md) · [概要设计](design.md) · [双方交接](../../../../模块概要设计/跨模块交接.md#x2-战役保存点与历史分支)

## D3.3 同一承诺的修复

从 main@bd61c45 加 D3.2 工作树追到结果。Battle.save 与 load_slot 分开判名，退出只信槽，未查询 E2 直接依赖。旧原件写后失读丢键，换槽和取消候选可越过发布结果。B3 撤权影响判断，跨场遗漏来源，历史返回过期内容。C2 遗漏初次到场配置。S4 同名片迁移不覆盖多片原方。无地点旧册遗漏车辆，可能留下没有车体的关系。保留已证旧档用途、正式签署、现有工作顺序和 J02 提交。按[修复边界](detailed-design.md#d33-修复边界)解除重复判断和无效复制。各组仅对本次交付重新判定。

## 起点与范围

玩家确认了自动保留旧历史、普通列表查来源、复盘可单独清理和禁止合并，见[四项决定](proposal.md#what-changes)。D3 另确认[旧档用途](detailed-design.md#原版证明和可用用途)及[自然记忆方案 C](detailed-design.md#个人经历)。本次以 `main@501976c` 的 [X2](../../../specs/checkpoint-coordination/spec.md)、[X4](../../../specs/battle-runtime/spec.md)、[模块概要](../../../../模块概要设计/模块概要设计.md#x2-存档与回放)和[归档后发现的结清冲突](../../../../专项审查/B4后复审/03B-X4归档后的架构决策.md#4-战役记录冲突后如何结束当前对局)为依据。追踪玩家选档至下一场出勤，包括只读历史和删除后的存续。以下是静态代码依据。已批准的产品决定、本地在途设计和现有代码分别记录。

[本轮实际交付](review.md#d33-修复)已更新选档、旧档用途及退出、个人交接与保留范围。下表的旧代码只记录提案时影响，当前使用入口以 [运行说明](../../../../game/runtime/README.md#存档和历史) 及 [P8 双方接口](../2026-12-24-define-vehicle-damage/并行交接.md#与-x2-的战役存取) 为准。

## 现有依赖

| 用途与原承诺 | 首次使用方与实际位置 | 提供方、写入方与来源 | 现有成立条件与隐含依赖 | 改动可能影响的行为 |
| --- | --- | --- | --- | --- |
| 选定战役再开局 | [Battle.open、restart](../../../../game/runtime/battle.gd#L16) 交内容，[H1.begin](../../../../game/structures/layout_entry.gd#L12) 在部署前就取地点 | [E1](../../../../game/scenario/entry.gd#L30) 交战役和地点，[X2](../../../../game/runtime/vault.gd#L74) 从当前战役册取值，还能回查旧地点文件 | 开局地址未标明选中的历史。各方按 ID 各读一次整册，地点缺项可能另取旧值 | 开新场、重开、重返旧地点必须先选定同一来源。新建战役与既有保存点丢失须分开 |
| 局中存取、续玩 | [Session 保存](../../../../game/runtime/session.gd#L157)取 X1、队列、E2 时刻与序号及各方进度，[Battle](../../../../game/runtime/battle.gd#L46)成功后才换实例 | [X2](../../../../game/persistence/archive.gd#L85) 续玩换分支，原方恢复，X4 核对同点回执 | 有原分支和局中证明，清单没有固定战役起点。只凭分支也分不清其上多个存档 | 续玩的原地点、未决行动、个人知情和原暂停状态不能被新进度替换 |
| 战后登记与重试 | [Session.finish](../../../../game/runtime/session.gd#L191) 冻结，取 [D4](../../../../game/command/objectives_entry.gd#L23) 终局及去向，再进结清 | [Archive.commit](../../../../game/persistence/archive.gd#L129) 收各方材料，把车并入装备包。[Vault](../../../../game/runtime/vault.gd#L103) 按战役 ID 核各类版本并整体替换 | 另一分支已改变同一地点或原件时，按最新版本核旧结果可持续拒绝。[换局与退出](../../../../game/runtime/battle.gd#L123)又受结清阶段限制 | 修复可恢复失败和永久冲突共用出口。保留不覆盖、同一终局只登记一次及未发布不得回看 |
| 下一场取得人、车、件和地点 | [H1](../../../../game/structures/site.gd#L20)、[H3](../../../../game/vehicles/continuity.gd#L8)、[E5](../../../../game/equipment/continuity.gd#L9)、[C2](../../../../game/people/body_register.gd#L16) 各取本方记录 | D4 给去向，H1/H2、H3、E5、H4/C2 各自封存。X2 按用途交付 | 同局恢复已有从原存档取起点的路径。跨场还要证明来源一致、间隔有据、同一原件去向唯一 | 一辆车留置或撤收同时影响乘员、装备和地点，不能只给车加分支号 |
| 个人经历与全局复盘 | [C2 读取个人记录](../../../../game/people/personal_files.gd#L26)，[X2 准入](../../../../game/persistence/archive.gd#L43) 后才开放各历史入口 | [B3 封存](../../../../game/memory/entry.gd#L38) 将经历票据交终局历史，C2 按战役、人物和记录引用读取。全局历史还依赖当前战役册中的终局证明 | 同战役、同一人可出现在不同后续。仅凭这两个标识不能证明经历来自选中分支 | 清复盘前必须保住下一场仍需的经历依据，删后不得借旧引用重新取得已清的全局历史 |
| 保存成本与文件寿命 | [Archive.publish](../../../../game/persistence/archive.gd#L120) 经 [prepare](../../../../game/persistence/archive.gd#L24) 写证明包，再经 [Vault.save](../../../../game/runtime/vault.gd#L49) 写含快照的槽位 | [E2](../../../../game/world/chronicle.gd#L84) 单独封闭含起始状态的事件段，[检查点](../../../../game/world/chronicle.gd#L189) 引用段目录 | 重写的是快照主体和目录，已封闭的段可共享。频繁保存还可能产生许多短段 | 轻量槽位不能放弃原件核对。回收需覆盖局中档、战役、复盘、读写中的实例和旧档引用 |

### 详细设计补查

- [装配](../../../../game/runtime/assembly.gd#L98)逐方取得存储入口，H1 在 `begin` 即可取地点，E1 同一阶段才解析地址。把选点放到 `deploy` 已经太晚。现有 [E1](../../../../game/scenario/entry.gd#L30) 只认带地点的地址，[C2](../../../../game/people/body_register.gd#L24) 和 E5 还支持只有战役身份的人员承接。须保留无地点和单场两种不同用途。
- [H3](../../../../game/vehicles/continuity.gd#L18) 遍历整组车辆，另处留置的同号车能阻止误建。[E5](../../../../game/equipment/continuity.gd#L24) 同时依赖地点、持有人与宿主。分组取用要保留异地排重和现场未列入初始部署的遗留物。H3、C2、E5 目前可各取缺省零间隔，且[车辆封存](../../../../game/vehicles/continuity.gd#L95)把车型、批次和正文同写。公共时基归 E1，分离正文与本次证明归各原方。
- [D4 结清](../../../../game/command/objectives_entry.gd#L23) 取去向时尚未取得 H4/C2 同点到场和生存结论。[P10](../../../../game/memory/README.md#L34) 约定 D4 批条目，[B3](../../../../game/memory/service.gd#L250) 的 `settle` 需要局内授权并通过 [C2.files](../../../../game/people/entry.gd#L57) 预填。D4 未申领这项操作。方案 C 改的是原产品约定。保留 D4 结论及人员资格的真实依据，删除逐条审批及其专用权限，不补接该调用。
- [B3 封存](../../../../game/memory/entry.gd#L38) 调 [C2 写入](../../../../game/people/personal_files.gd#L128) 后又把票据交回 X2。[装配](../../../../game/runtime/assembly.gd#L89) 按登记名注入 `sealed_info`，[B3 历史](../../../../game/memory/service.gd#L378) 又带出票据。C2 接管唯一的 `continuity` 登记，B3 保留按原视角交付历史的职责，退出新档的票据转交和历史取票。
- [C2.configure](../../../../game/people/personal_files.gd#L26) 目前在恢复前取关卡指定票据，[B3 出勤](../../../../game/memory/service.gd#L87) 通过 [Experience.add](../../../../game/memory/experience.gd#L48) 写成新经历。改从所选点取本人状态，按实际经过时间续接。[B3 恢复](../../../../game/memory/service.gd#L325)依赖在场身份、关联和本局时基，[C2](../../../../game/people/personal_files.gd#L139) 目前也把前史和预填内容写进局中档。新格式只留未采用的取用依据，已采用状态由 B3 保存。同局及回看只恢复原进度，旧票据由原方按原版解释，不换发访问权。
- [预定增援](../../../../game/people/body_register.gd#L139)可能在切换后很久才到。[B3 出勤入口](../../../../game/memory/service.gd#L70)只处理实到者。把私有版本解释留到首次到场会错过拒绝候选的时机。新场和续玩均在切换前由 B3 核必要状态可用性，采用推迟到真正到场。
- [换任撤权](../../../../game/memory/experience.gd#L129) 会标记关联行，当前[读取结果](../../../../game/memory/experience.gd#L198)按权限遮掉部分内容。B3 结清取自然记忆状态，不沿用旧 `settle` 按 `restricted` 整条排除的逻辑，也不把当前查询结果或原件当成记忆。局内资料权限照旧。
- [局中与终局槽](../../../../game/runtime/session.gd#L179) 都能写入路径。[只读准入](../../../../game/persistence/archive.gd#L43)还依赖完整快照和最新册。清理须覆盖已打开的历史视角、旧路径别名、独立对局、尚未切换的候选和非 X2 自有块。终局摘要必须可以脱离详情读取。
- [登记](../../../../game/runtime/assembly.gd#L16)只收已有的封存函数，[产品入口](../../../../game/product.gd)目前只列构造器。缺少独立的必交声明。当前 [Archive.decode](../../../../game/persistence/archive.gd#L100) 对带清单存档直接比较版本，且 [Session](../../../../game/runtime/session.gd#L87) 会比较原回执。须让原方在严格比较前有机会按原件无损迁移，保留无清单旧开局的原限制。
- 实施2 在 `501976c` 留存的 [H3 入口](../../../../game/vehicles/entry.gd#L41)已有分源核对与 `H3.material` 旧档导入，H2 已退出代填。当前只作共用版本的前置依据。P8 始终以 E2 实际成员为占位依据，H3 不另存占位表。

### D3.1 交接修复

- [结清](../../../../game/command/settlement.gd#L31)先过滤死者，[人员封存](../../../../game/people/body_register.gd#L117)只认其乘车结论，[装备](../../../../game/equipment/continuity.gd#L107)又看是否撤回。沿用 [H4.9–10](../../../specs/personnel-casualties-and-rescue/spec.md#requirement-h49-唯一写入终态和更正)，E2 既成占位、原件随附与出勤许可分开。涉及实施2 6.2、6.13。
- [D4](../../../../game/command/objectives_entry.gd#L28)、[人员](../../../../game/people/body_register.gd#L24)和[原件](../../../../game/equipment/continuity.gd#L12)各自取战役号，若只在最后改变发布目录，旧档仍可能被要求交父点和跨场资格。E1 唯一确认地址，X2 从实际来源限制用途，撤掉 C2、E5、D4 的推断。原地址仍可用来还原旧局。
- [Battle](../../../../game/runtime/battle.gd#L46) 在切换前已激活候选，[Session](../../../../game/runtime/session.gd#L87) 原先在旧空开局跳过整段普通核对。实施四第 5 组已改为同点重收，签发来源只来自本次导入。S1 采用 X3 第一组 J02/J02b 的 X4 唯一提交入口。S4 先完成原方空证，按用途复用 A2，避免改两次同一接口。X3 负责通用候选和模型侧，X2 负责出处、根点和原证比对。

## 保留、删除与补齐

| 原有行为或缺口 | 必须保持的后果 | 退出的实现、规格与接线 | 新承接方和必要前置 | 不应受影响的模块 |
| --- | --- | --- | --- | --- |
| 续玩与回看已有不同权限 | 续玩新分支，回看原分支只读 | 用最新战役册替代所选来源、以关卡提供的独立票据拼接跨场经历 | X2 在首次读前固定来源，各原方按该来源核对原件及经历 | B1 送达、B2 感知、B3 本人记忆和 B4 知情规则 |
| 同点封存及原方版本保护 | 完整发布、拒绝错配、可重入 | X2 逐类解释业务字段、车辆借装备包提交、永久冲突只能重试 | 原方交限定结论和引用，X2 校对共同关系，X4 管阶段和安全退出 | D4 胜负、车辆回收、H4 伤情及 E3 授权 |
| 槽位和归档混有重复内容 | 原始记录可核，未发布不可见 | 新格式停止将快照再写入槽位，取消把整份复盘当续战必需品的依赖 | X2 维护发布和可回收范围，原方列必要引用，沿用现有分片 | E2 历史查询、X1 时钟、X4 连续调度 |
| 车辆、装备、人体记录各带规则内容 | 原版定义可准确取回 | 不为去重比较实例字段，不用现行配置替旧版 | [H3](../../../../game/vehicles/continuity.gd#L94)、[E5](../../../../game/equipment/continuity.gd#L136)、[H4/C2](../../../../game/people/body_register.gd#L115) 确认同一冻结定义，X2 沿原引用保留原件 | 原方伤损、演进和迁移判断 |
| [读文件](../../../../game/runtime/vault.gd#L29) 以空值表示打开失败或内容异常 | 未确定发布时绝不重写和误报 | 退出仅可重试的限制，不把读失败当作不存在 | X2 在发布入口区分可信缺失和不可判定。X4 在停止写入、说明风险后允许退出 | D4 结果、已发布记录 |
| 同槽反复写入可能积存已替换的快照 | [E2 正在写的段](../../../../game/world/chronicle.gd#L84)和[已存的检查点](../../../../game/world/chronicle.gd#L189)均受保护 | 退出快照正文双写，不建第二份引用账 | X2 复用恢复依据处理旧快照和已撤销详情。不可判定的依赖保留 | 其他槽、旧档和复盘权限 |

继续实施时，实施四已提供外层原证核对。按[D3.2 交付次序](detailed-design.md#d32-独立交付与共同启用)在同一处接续，分开本方供给、现用退出和共同启用。版本由可信产品统一选择，旧原件及其他线的工作保留。

## 并行分工与写前判断

- 实施2 的 [H3 第六组](../2026-12-24-define-vehicle-damage/tasks.md#6-保存战役与交付)与[跨场首次出勤顺序](../2026-12-24-define-vehicle-damage/detailed-design.md#跨场首次出勤的供给顺序)为在途依据。`501976c` 留存了 6.5、6.7、6.14 的阶段成果，6.6 仍待 R6，6.1–6.3、6.8–6.13 仍待衔接。H3 方维护 P8 的业务版本、来源证明、持续段和采用，包括 6.14 的车辆材料回执迁移。X2 方维护共同清单、选定来源和发布。双方在第六组接入前重读[同一份交接](design.md#与实施2的交接)，尤其是 `scope`、`seal`、首次读取和旧档版本。若需要改变公共入口，先对齐提供方再切消费端。
- 实施1 的 [R1、R6](../2026-12-24-fix-runtime-dependencies-and-access/impact.md) 负责原采样与限定证据，[持续行动](../2026-12-22-define-continuous-actions/design.md)负责行动分片、等待与续办。X2 仅核共同出处，沿用 [B4 的历史隔离](../../define-player-visibility/specs/simulation-event-scheduling/spec.md)和 [X4 归档分工](../../../specs/battle-runtime/接入记录.md#并行变更的归档顺序)。既有五份修复、区域时间判定不在本变更。
- [X3 第五组](../../define-model-inference-scheduling/tasks.md)的 5.6、5.8、5.12、5.21 和 X2 共享旧组合转换、原证明核对与受限引用。按 [J15–J18](../../define-model-inference-scheduling/detailed-design.md#保存和恢复的次序) 共用一次 `admit/decode` 和恢复后比对。5.8 的 X4 动作限于重收、转交和执行切换，5.21 的比对由 X2 完成。B3 局内未完工作、换签与领取归对方 5.2、5.14，不能随 S7 带到下一场。
- 实施2 的 [H5 第六组](../2026-12-24-define-projectile-and-effect-propagation/tasks.md#6-暂停后沿原作用继续终局不改过去)采用 X2 的 S4 同局存取和原版准入。H5 交本方分片和前后核对。[Q3 已选 A](../2026-12-24-define-projectile-and-effect-propagation/proposal.md#请一起决定的三个场面)，X2 沿用 D4 截止点，S5–6 收原方终局结果，S9 按权限获取原始因果和未达记录，保留可续玩原档。
- 本轮修订本目录、共享交接的 X2、H3、H5、U8、J17 索引、模块概要的 B3/C2/D4/X2 交接和实施2 [并行交接](../2026-12-24-define-vehicle-damage/并行交接.md#与-x2-的战役存取)中的反向入口。H3 的业务设计、任务进度和代码仍归实施2。实施1 的[本人复查](../2026-12-22-define-continuous-actions/detailed-design.md#没有预设条件时谁来复查)不使用 S7 封存权限。S4 恢复与 S7 续接均不冒充新消息或重复产生已确认的提醒效果。未确认且仍有效的提醒可按原位置重领。旧档可证明的范围、实际数据量和磁盘耗时仍未知。

实施四第一组已提供 X4 的 [J02/J02b 入口与提交次序](../../define-model-inference-scheduling/首发组合与并行开发.md#实施中的符号交接)。实施三 1.4、1.5 负责 X2 选定来源、重开资格、起时与提交前最后确认。Battle.begin_restart / continue_open 已取 Archive.restart_source，Session.check_reopening 在候选准备和提交前复核，正式生效走 Session.commit_activation。X2 已接独立局来源与旧号拒绝，实际选点和新根最后发布仍待接。禁止另开切换循环。

实施四第 5 组提前在 [Archive.decode / compare](../../../../game/persistence/archive.gd) 补入原证与转换预期比对。Session 只提交 _graph.contributors("upgrade") 及重收结果。沿用 manifest 3、原用途和既有发布，B1、B3 各报前序版本 1，X3 报原来未装配。实施三 S4、S9 在同一处接战役来源及相应版本，保持原件先核和同点后比。X3 受限材料随原方分片封存，不经玩家视角或跨场注册跨越权限。

## D3.4 影响

- 01、05、08 由 H1 首取与 H3、C2、E5 部署倒查 Archive.scope 和 Vault。旧册读取改在候选内固定，退出按模块各读最新册。只作用于第三版新战役部署，恢复和独立局不借现册。
- 02、09 由人员封存、D4 资格倒查 H4.attendance、C2.attendance 办理及其原队列回执。H4 和 D4 同步改读按身份分组的成功结果。P8 仍负责场间间隔、未解除占位。
- 03、04、07 由 B3 取材、M10 和空间知识倒查 B1 送入的分件依据、回忆期限与遗忘。保护个人判断，不扩大模型或玩家权限。
- 06 涉及 Battle.leave、Archive.commit 与 Vault 原件。只认已确认的恢复来源，不能自动补交未知终局。按[接续表](../../../../模块概要设计/跨模块交接.md#主干统一接续)整组撤回相应原方及使用方。

### U1 修订 9 · 个人经历截止
替换 C2 对所有人统一以终局时间封记的路径。E2 出据，B3 私有留存、同点核对与结清投影，D4 缩小授权，C2 写本人记录。调用方和版本同步切换，不改 S7 数据形状、持有人、揭示周期及战场物理规则。旧档不补造离场。运行链、D4 结论和战役写入分别按 U1 2.2、2.13 和第 5 组登记。
