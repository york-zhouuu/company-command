# B4 玩家知情范围 · 正式运行协议 v1

[设计](../../openspec/changes/define-player-visibility/design.md) · [十四项供给与六项用途](../../openspec/changes/define-player-visibility/设计交接表.md) · [双方登记](../../模块概要设计/跨模块交接.md#玩家知情范围)

## 玩家多看见的那一部分

林川仍能上行，亲眼看清一辆车。玩家可以先判断是否改派二班。连长本人没有这段目击，排长、班长也不会因此获得新经历。玩家说「桥东疑似有车」时，下属实际接触到的是这句话。接受、质疑、再核对和执行各有自己的时刻。玩家失去岗位时只能看公开地图、目标和时间。

引擎按有效微秒在最后一个同刻结果结清后更新。时间范围包含起点，不包含截止，距离单位为米。玩家端没有世界查询、角色取材、自动瞄准或指挥接管入口。只有玩家主动表达的文字和核准的任务内容可以通过发令入口离开界面。

## 上游与唯一写入方

| 交付 | 原方入口与采用 | 撤回或失败 |
| --- | --- | --- |
| U1、U2 | [G6](../resources/visibility_catalog.gd)冻结内容。[X4](../runtime/assembly.gd)提供有效时刻、运行代、分支、用途和结清回调。[C2](../people/command_directory.gd)把实际在任资格和公布的名册分开。[D1](../action/command_authority.gd)从已知关系列出两类对象 | 缺岗位、地图、规则版本或指定接收通道，候选退原方。职责空缺与资格暂失撤销旧任入口 |
| U3 | [B1 T8 v2](../communication/sharing.gd)按真实收件、接收任期、订阅字段或独立标记生成有效集合 | 迟到旧版不覆盖新值。同名标签没有合并权。过时停跟，撤权收回该项 |
| U4 | [B3 P5 v2](../memory/briefing.gd)被动投影本人材料，按来源保留限定、失忆、争议和获准反馈。只在有效任期采用 | 岗位变化不沿用前任私人经历。不会为地图执行回忆、标记已读或消耗模型预算 |
| U5、U14 | [D5](../command/orders.gd)保存原话、限制、本人或岗位归属、版本、待交义务及真实回音。[B1](../communication/service.gd)提交真实消息，设备事件和实际读到的回复独立回到原版 | D1 在发布与实际适用时分别核权。退任、失效或未读均不能伪造远端回执。旧人被点名的版本不改投 |
| U6 | [D3](../command/assessment.gd)按 D5 实际任务版结清条件，D5 和 [D4](../command/objectives.gd)采用同一结果。D4 按冻结的公开条件发布 | 成立、未成立和缺事实分开。来源缺失退 E2 或 D3。尚未公开的变化不推进公开版本 |
| U7 | [B2](../perception/exterior.gd)将实际看见的表面采样限定到原时点和误差。本人路径由 B3 随简报交付。共享路径独立交付。[H2](../structures/destruction.gd)按原结构版本返回采样片区 | 失权移除片区。口述、猜测、失真记忆无法换取真实构件、完整网格或新版本 |
| U8 | [G6](../resources/communication_catalog.gd)先拼接输入再确定句界。B1 固化单元，[E3](../action/media_operation.gd)和 E2 交实际发声、播放或中断时段。[B2](../perception/attention.gd)只按个人连续听清的整句向 B3 交正文 | 逗号不切命令。声响、原句、录音重听、设备转写和终端文字分别记时。未听清不给缺句计数。发射完成仍沿用 W7 |
| U9 | [X2](../persistence/archive.gd)在共同保存点保存来源版本、待交进度、限制与当时许可。按结清证明开放终局历史 | 中途档不能升级为历史。缺材料、分支或进度冲突退候选，原局原档保留 |
| U10 | [B1](../communication/coverage.gd)通过 E5 现有端点、实际路径、局部条件与编组交连续上行联系段 | 方向独立。路径切换仍可达就保留原段。失联截断待开放样本，原消息继续传播 |
| U11、U12 | [外界观察](../perception/exterior.gd)按注意后的实际辨认交给 B4。[E2](../world/disclosure.gd)按提交后的 E3 动作、同次 E5 发射与 H4 外显征象交本方表现 | 不显示目标、弹道终点、私语、真实诊断、未觉察对象或个人意图。被搬运不算主动协助 |
| U13 | [额外共享](sharing.gd)按单位资格与生效中的秘密阶段独立限制。真实传达按 B1 的获准收件走 U3 或 U4。公开阶段或实际发射与可归属目击共同成立才解除相应限制 | A 不扩大为跟踪。C 仅限当事人本阶段，仍需当前观察和有效联系。断联期间不得追补 |

[来源页](../runtime/edition.gd)在原方按授权域签发不透明引用。B4 以已采用版本取变化，版本不连续改领完整集合。每个完整语义项包含限定，跨页先收齐，读到末页后才整体采用并确认。来源可在确认前重交。对局暂停只读。来源失败停止相关发布，故障交 E1，不能把暂时拿不到记录理解成消失。

## 冻结内容与运行边界

- `modules.E1` 的 `player_post` 指向连级岗位。`public_map` 只含内容作者公开的地形、版本和楼层。`command_stations` 每项声明本方 `post/channel`。没有玩家岗位的对局只提供公开用途。
- `C2.positions` 按岗位给 `side/role/parent`，角色为 `company/platoon/squad/direct`。可配 `group/members/unit_type/label/listed`。正式代理使用新任命的 `posts`、`term` 和有效期。`C2.directory` 按人交可公开字段，`appointments.announce` 决定变更能否直接公布。履历资料要单独依 C2 与 B3 取得。
- `G6.visibility.version` 为 1。`step/bearing` 限定位置和方位。`refresh/observation/sound/stale/retain/delay` 用模拟微秒。`page/fields/surface/secret_types/local_range/inherit_orders/terminators` 控制续页、公开字段、片区、资格、本地范围、交接和句界。通道与端点仍取 G6 通信规则及 E5 的可用功能。
- `D5.initial` 按 `id/post/version/since/until` 登记责任，可含 `secret` 和 `condition`。条件指定 `subject` 和 `kind`。`present` 取在场状态，`zone` 取 `bounds`，`structure/functions/hull/passage/pose` 用字段路径和目标值。`hold` 为连续维持时间，`continuous` 区分一次性达成与持续要求，`signature` 要求有权人主动签收。
- `D4.objectives` 声明 `id/label/until`，绑定 `task/version` 或 `fact`。`announce/withdraw` 限定展示时段，`publish` 支持 `always/met/deadline/end/never`。终局结果只发布获准字段。其他验收种类、综合胜负与战役玩法仍由原模块承接。

## 下游实际调用

E1 为登记消费 `B4` 的正式所有者交 `resources.B4.call(operation, args)`。只能用自己的用途。以 `take` 取首份。沿用返回的 `grant/version` 时用 `grant/since` 取变化，`reset` 要求替换旧集合，`withdraw` 删除旧项。带 `page` 调 `next` 直至 `complete`，一次采用后 `confirm`。每项有 `ref/revision/data`。用前 `check`，用后 `shown` 的 `action` 记录 `shown/start/stop/failed`，失败不消耗一次性事件。完整范围确认后可以取后续变化，带过滤条件的结果只代表本次查询。释放用 `release`。`refresh` 清旧引用再取，`unavailable` 停止使用，`stopped` 结束跟随，`expired` 不播放。空页不证明未知实体不存在。

| 消费方 | 已提供的交付与消费责任 | 接入状态 |
| --- | --- | --- |
| O1 A1 | 任务板分列 `contacts` 和 `assignments`，按版本显示命令与可知反馈。另订阅 `D5`，用 `resources.D5.call(proof,message)` 交 D1 核权。证明绑定当前观察人、任期、运行代 | 服务已接 D1、D5、B1。指挥界面待 A1 |
| O2 A2 | 人员、岗位、外显状态、可见报告及 `lookup` 查阅资格。引用限当前版本与任期。实际阅读仍经 C2、B3 | 人员界面待 A2 |
| O3 A3 | `query` 可按 `bounds/floor/types` 筛公开样本。点选调 `select`，附 `ref/revision/to`，接收方用 `redeem` 领取 `selection`。A1 仅领获准地点或方向、误差与时刻 | 地图交互待 A3 |
| O4 A4 | 按视域领取获准场景和方向音。一次声音先复核再提交实际反馈，不能重播。资源异常交 G6 | 音画组织和实际渲染播放待 A4、F2、F4、F5、G4、G5 |
| O5 F3 | 领取 A3 转交的定位后用 `follow` 和跟随票续取，`camera` 交 `bounds/listener` 给 A4。失联或失权清锁，重联须重选 | 镜头待 F3 |
| O6 X2 | `Battle.player_history(at,role)` 只读当时许可的 `permitted`、已呈现的 `presented` 和包括停止及失败在内的 `feedback`。`Battle.outcome()` 取获准终局结果 | 会话存取和只读查询已接。回放播放器待 X2 |

正式命令给 `id/version/order/kind/target/channel/parts/constraints/until`，`kind` 为 `order/amend/cancel`。`target` 必须是获准岗位，`named` 可限定具体在任者。`post_owned` 决定可否按岗继承。`report/request` 可联络普通成员，不创建任务。所有可传达的文字都须由发送者表达。不能把地图引用当成自动瞄准或收件权限。对有权接任的角色，C1、C3 在本人的授权范围内调 D5 的 `assume/sign/open/covert/end`，履职决策由各角色作出。命令中的 `secret` 授予进入秘密阶段的资格，实际进入由在任者选择 `covert`。重复声明同一阶段不会重置既有暴露。开局内容声明的秘密任务按其生效期开始。角色决策后端未接入。

## 存档和分支

普通存档按整点材料固化，续玩换运行代与分支，旧引用、续页和镜头票不再授权。恢复时按同一来源基线接续，既往声音不补播。旧档仅在能证明没有在用的玩家联系、任务、消息或待辨认依据时接续，未知的历史显示未记录，缺少连续依据拒绝该候选。

`Battle.request_finish("rules")` 只接受已公开关闭的必要目标，`request_finish("abandon")` 请求放弃。只展示 B4 已有的 A1 信息和授权区域。用 `confirm_finish(token)` 确认或 `cancel_finish(token)` 取消。暂存、暂停和退出不视为正式结束。结束成功后 `save` 保存封存档，`load_slot(path,true)` 仅接收该档。所有全局用途按终局证明、对局、分支、版本与时点核对，不能用全局事实回填玩家视野。
