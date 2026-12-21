# G3 · 空间与碰撞查询 v1

[正式约定](../../openspec/specs/spatial-queries/spec.md) · [按消费方查进度](../../openspec/specs/spatial-queries/接入记录.md#下游接入表) · [G6 几何](../resources/README.md) · [E2 空间投影](../world/README.md#空间事实给-g3)

一处墙洞可以让观察者看见对面的局部表面，也可能容不下正在转弯的担架。这里分别计算视线和运动接触。B2 判察觉，E4 判通行，D2 判许可，E3 决定实际进度，E2 发布事实。玩家、Agent、规划器和音画端都不持有几何入口。

## 装配和回程

| 时机 | 生产方与交付 | 采用与失败处理 |
| --- | --- | --- |
| 建局或恢复 | [X4 组装](../runtime/assembly.gd)登记 G6 与 G3。G3 的 [install](queries.gd) 经专用审批取得 E2 第 2 版读取权，`connect_owners` 取得 G6 | [时间线](timeline.gd)从 `spatial_snapshot` 建立本实例索引。[G6](../resources/geometry_catalog.gd) 解析指定版本。任何必要输入不齐，返回来源与原因，E1 不切换 |
| 推进、查询、保存 | X4 以 X1 已推进的有效微秒和 E2 已发布序号为准。G3 从 `spatial_changes` 分批取得左开右闭的变化 | [索引](index.gd)按提交整体替换变化对象与新旧附属范围。空批也接续终点。失败时保留最后完整截面，向 E1 报错，不能把旧截面当成当前现场 |
| 询问 | G3 给每个受信使用方签发限定用途的 [端口](endpoint.gd)。调用方给范围、形状及原请求，G3 给局部结果 | 缺资料由原提供方补。使用方自行决定重取、等待、放弃、是否采用和如何反馈，不把候选直接交角色 |
| 生效前 | [E2 发布](../world/publication.gd)经 `world.bind_review` 交同轮拟变化。G3 按贡献键给复核依据 | E2 核对并发布或退回。G3 不提交位置、许可或任务进度 |
| 结束与恢复 | [Session](../runtime/session.gd) 负责阶段与切换。X2 保存公共边界，G6 保存目录清单，G3 保存规则、精度、投影、资源和截面 | 不保存索引、授权、分页句柄。恢复时从 E2 重建，对照原内容和版本。不支持的版本拒绝载入。切换成功后旧入口全部失效 |

## 调用方接入

1. [E4 入口](../traversal/entry.gd) 通过 `G3.geometry` 按用途申请净空、局部重叠与运动依据，分别向 D2 和 E3 交付受限结果。B2 通过 [E2 个人授权](../runtime/README.md#个人感知的受限入口) 按实际接触及本人读取范围取得 `G3.observe` 的结果。指定来源不能省略 `source` 改作范围发现。G3 取得 G6 几何查询、版本与清单。现场权不交 C4 或个人估算端。
2. 调用签发函数 `issue.call(request)`，以受信的实际工作为审批依据。审批方从本次职责给出下表的授权，拒绝时返回空。消费方不能从关卡数据自授权限。每次领取前重查，失效就撤销。审批与权限只在受信模块间流转。
3. 使用返回端口上唯一获准的操作。请求与结果都是值，不能提交节点、模型、回调或持有世界索引。需要在新实例继续的工作由使用方保存原目的、有效时间、已采用结果和剩余事项，换局重新申请，不能重新发布已采纳的结果。

| 授权项 | 含义 |
| --- | --- |
| `purpose / actor / since / until / radius` | 操作、主体、有效微秒范围与米制半径。用途与装配角色固定对应 |
| `subjects / geometries / exclude` | 可指定的共同参与者及其他拟运动主体、可追加的形状引用和允许排除的对象。未授予则为空 |
| `senses / offset / direction / half_angle` | B2 允许的感官、观察点局部偏移、单位方向与半角。缺省为原点、负 Z 与 π。请求只能缩小 |
| `sources` | 经本人批准的刺激引用到 `{basis, sense, position}` 的映射，取自 E2 事发资料。不能随意提交声源坐标 |
| `history` | 允许只读历史用途。局内 B2 可依原有效观察时段取样。无历史授权的执行查询只能取当前已发布点 |

## 四种请求

每次带 `id`（该端口内的非空字符串）、`version = 1`、`actor`、`point = {run, at, seq}`。`at` 为 X1 有效微秒，`seq` 为 E2 提交序号。可带 `exclude`、`defer`、`page_size`。世界单位为米和弧度，Y 向上。`modules.G3` 接受 `rules = 1` 和几何精度 `meters / micros`，默认 0.001 米与 1 微秒。

| 用途和调用者 | 业务参数 | 返回如何解释 |
| --- | --- | --- |
| B2 `observe` | `sense` 必填。可给终点 `through`、方向 `direction`、半角 `half_angle`、`radius` 和移动采样间距 `spacing`。查一次事发传播时给授权 `source` 键，不再给终点 | [观察](observation.gd)按部件聚合 `candidate / part / samples`，给当时表面射线和按米排序的遮挡区段。`sources` 给指定传播路径。未知目标无需编号。未取样表面不能推断为无遮挡 |
| D2 `overlap` | 可给 `from / to` 和多份 `claims`。每份含 `geometry / local / from / to`，这里 `local` 直接相对世界。比较拟占区域时与拟运动分开请求 | `windows` 按输入下标列两两共同时间、时间不交叠与可测净距。`items` 区分现场交集与相互重合。D2 结合实际占用和各方许可处理争用 |
| E3 `sweep` | 必须给 `samples`。可带共同人员、相对运动、转向和载荷 | [运动接触](motion.gd)交初始状态、进出时间、法向、部件与同时最早接触集合 `earliest`。顺序不分优先级 |
| E4 `clearance` | 可带上述运动和 `sections`（主体局部探查偏移数组）、`step`（采样间距）、`distance`（测距上限） | `sections` 给各时刻起点、地面与顶面、左右测距、可求的宽高与坡角。`clearances` 给部件净距、下界及法向，`narrowest` 是侧方或上方最小余量。无命中只说明实际探查距离内未命中。连续支承、承载与通行归 E4 判断 |

[动作输入](attempt.gd)中 `samples` 为严格递增的 `{at, point, basis?, host?, pose?}` 数组，至少两个点。`point` 在这里是向量。与 E2 一样，相邻节点在同一宿主坐标系内插值，换宿主须另立边界。`participants` 为实际共同成员，`together` 和 `others` 分别以主体标识映射共同方与竞争方轨迹。`payloads` 可增加 `{geometry, pose?, local?}` 轮廓，此时 `local` 相对主体。实际附着物随宿主参与，不重复添加。未来时刻只描述本次尝试。

## 覆盖范围和领取

- 结果带 `id / actor / purpose / version / point / through / precision / resources`。`coverage.ranges` 记录各时段及查询包围范围。包围盒只供确定复核范围，实际射线、截面和接触见明细。`coverage.uncovered` 标出缺口，缺整份依据时标记 `whole_request`。接触的 `initial / entry_state / entry_gap` 表示是否始于起点、进入时的状态与间隙，`enter / exit / state / gap` 表示时段和段内关系。刚好接触后再穿入，与起步时已经穿入是两个结果。几何算法见 [形状求交](geometry.gd)、[连续运动](contacts.gd)和[分段变换](span.gd)。
- `pending` 可经 `resume_request(id, 0)` 领取。`partial` 有 `next` 时用 `resume_request(id, next)` 续取，页偏移只指条目。合并各页后再取末页汇总。无下一页但仍有缺口，须调整问题范围或精度。转向细分、截面或观察采样超过预算时保留缺口。`complete` 只说明所请求范围已算完，仍可能有障碍或精度内无法确定的关系。
- `cancel(id)` 撤回未完成工作。`cancelled / already_served` 不产生新的采用机会。重复引用不能改内容。`obsolete` 丢弃过期依据，`missing_basis` 回原提供方，`forbidden / invalid_request` 纠正用途或请求。暂停时不领取新结果。读档、结束、授权撤销后不得续用旧端口。

### 整车与附着关系

E3 的失支运动、E4 的驾驶和牵引以 `body_sweep(paths, begin, end)` 交同一段的各条世界轨迹。G3 用当前索引取得真实部件，牵引与被牵引车辆同步平移，忽略组合内部接触。缺少运动实体或实体形状时退回调用方。结果只包含该段最早接触及原有精度信息。

[E2 的私有截面](structure_sweep.gd)按实际挂接使用同一套索引规则。承重按该批次的宿主归集质量，H2 按实物接触承载。成员变动时重取支承，稳定物不增加时钟。私有计算不写公开索引，不增加存档数据。

## 提交前复核

[空间索引](index.gd) 仅保留最近一批变化前后的包围盒。E3 请求 `local_basis` 时，前后范围都不相交则沿用原依据。跨过多次更新或没有可比记录时重取局部几何。首次结构接触预测可在同一轮扫掠纳入拟移动对象及其附着物留位的可能，正式结算只使用实际路径。

同组共同运动只扫掠一次，仍逐人复核原依据。换座只承认同组声明且与最终目标和姿态相符的转换。E3 挂起时可用 `local_basis` 比较行动范围内的几何变化，仅取得摘要。

完整的非观察查询在末页返回 `hold`。当业务判断需要保持净空、支承、某块空地或共同运动条件时，调用方在计算前段结束后保留对应原请求与 `hold`。E3 把本次实际采用的几何依据放入 `draft.spatial.holds`，同时给 `actor / from / to / samples / target / pose`。缩短、改道或更换姿态后重新取对应段，不能沿用原路线。E5 的物理装拆给 `item / from / target`，离散换位只查新位置。

1. E2 的 `Publication._review` 提交 `{key, group, request}` 及同轮 `{key, patch, paths}`，只含允许的空间投影。`group` 关联共同提交，`key` 关联各自贡献。
2. [局部依据](basis.gd)比较原来覆盖的空间、形状、时刻与拟运动，空处也参与。变动落入原范围且不能直接确认旧条件时，退回原负责方重新判断。远方无关变化不因全局序号变化而直接作废。
3. [复核](review.gd)在当前截面重新计算相对运动与最终装配关系，包含同轮进入者和被替换的部件。仅在依据完整、未发生穿入或无法判清的接触时返回 `clear`。接触地面本身不决定动作成败。回执按贡献键包含 `key / point / coverage / version / status`。
4. E2 只采用本轮有效的 `clear`。缺证、过时、相交、精度内不确定分别退回 `missing_geometry / obsolete_geometry / spatial_conflict / uncertain_geometry`。有一组退出时，按剩余候选复核，离开者可能仍在原地。已结清的其他事实保留。

**交付与接入**　X4、E2、G6 的空间数据与提交回程已有代码连接。[B2 取样](../perception/sampling.gd)已使用观察和传播路径，[感官处理](../perception/senses.gd)只采用有效样本。E4 的现场判断见[通行与寻路交接](../../模块概要设计/跨模块交接.md#e4-通行与寻路)。未进行游戏测试。
