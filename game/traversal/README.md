# E4 通行与寻路 · 正式接口 v1

[产品约定](../../openspec/changes/archive/2026-12-20-define-traversal-and-pathfinding/design.md) · [采用记录](../../openspec/specs/traversal-and-pathfinding/接入记录.md#下游接入表) · [G3 v1](../spatial/README.md) · [E2](../world/README.md) · [X4](../runtime/assembly.gd)

角色能按错误的记忆走向一处已经断掉的楼梯。E4 只在本人试图通过获准路段时核对现场。结果交执行方，谁看见断口、谁知道另一条路、是否需要改令，仍由感知、通信和决策各自处理。

## 三个使用方

| 使用方 | 从哪里取 | 交付与后果 |
| --- | --- | --- |
| C4 | 声明消费 `E4.personal` 和 `D1.eligibility`，按同一出勤依据调用 `take("E4.personal",[proof])`，取得该人的[个人端口](personal.gd) | `estimate(request, budget)` 给有依据的路线、条件、未知段和代价。C4 承接材料生产与采用。当前没有 C4 或真实 Agent 的调用 |
| D2 | [预留与转让](../action/reservations.gd)的 `approach` 提供本次局部走法。声明了 passage 的资源必须带申请 | D2 通过 `assess(cut, application)` 取通行条件并发起本人用途的 overlap。资料不够只影响本次申请。有效许可绑定申请人、方式、队形、方向、人数与资源，入座时重新核对 |
| E3 | [入离座](../action/occupancy.gd)的 `start` 接收位置曲线、目标挂接、实际姿态和 `choice` | `travel(cut, motion)` 汇合 E4 净空与 E3 扫掠。共同时间段变短后重新取得本段证明。E3 只提议能确认的连续部分，E2 发布位置并和 D2 共同兑现。其他动作须由 E3 各自发起 |

[X4](../runtime/assembly.gd) 先装配 G6、G3、E4。每个实例建立独立的[签发记录](grants.gd)。E4 的时间读取端不含实体。现场按目的、时间和对象取得单次读取，几何按用途、时段、半径、参与者、宿主及轮廓另行申请。C4 没有现场端口。暂停只保留进度，结束与换局使旧端失效。没有请求时不创建动作。

## 正式内容

`modules.E4` 的 `version` 为 1，`methods` 按方式名索引。未声明方式的地图可装配其他职责。需要该方式的请求返回 `missing_basis`，不会自行补参数。方法数据由内容提供，[规则](rules.gd)定义单位和比较含义。

| 字段 | 约定 |
| --- | --- |
| revision、kinds、poses、formations、min_people | 内容修订、适用实体类别、已有姿态、合法队形、至少需要的实际人员数 |
| sections、step、distance、radius | 每个必要支承部位的局部 Vector3 偏移集合、最大采样间距、射线测距、从本段起点算起的局部授权半径，均以米计。测距和偏移不能超过半径 |
| width、height、turn、margin | 要求的全宽、净高、转向直径、轮廓之外的额外余量。截面开口按全宽比较，G3 已算过轮廓的净距只比较余量 |
| supported、reach、rise、slope | 是否依靠地面、探查原点到可支承面的最大距离、允许阶差、允许坡角。角度为弧度。坡度和高差分别判定 |
| speed、turn_time、max_spacing | 可选速度范围为米每秒，转向时间为有效微秒，协作间距为米。缺少估时依据不报秒数 |

[实体声明](../world/schema.gd)由原生产方经 E2 交付。实际移动主体需要 `mobility.methods`、`pose` 和几何引用。需要承载判断时，主体及随行实体按自身 `mass` 提供公斤数，不含子件。按数量变化的物品可声明 `mobility.stock_mass`。方法需要部件时，`mobility.requirements[method]` 列出 part 和 function。E4 只查实际随行部件的功能。H4、C5 的限制只投影 blocks。独立共同物按身份算一次，实际附着物沿 E2 的成员关系随主体移动。

`passage` 给 open、directions、methods，可附 turn、capacity 与前提。支承 `support` 给 active、非空连续区标识 span、剩余 bearing、该区可以保证连续性的最大采样间距 sample_limit 和可有向衔接的 joins。内容方只可为确实连续的区域给同一标识。间距、衔接、实际测量任一不足，不能宣告连续。[H2](../structures/destruction.gd) 的可破坏面只确认接触，不提前用剩余承载判定人数或拒绝通行。E3 随动作提交足迹，E2 共同确认。其他承载与 [H3](../vehicles/README.md) 保持独立。伤害如何产生归相应模块。

## 个人空间

请求按 actor、id、generation 和 version 绑定。at、until 是本人的材料使用时刻和有效期限。start、goal 是个人地标或目的地称谓。材料 `material` 含 revision、nodes 和按需给出的 edges、areas、accuracy。随材料保留原来源、观测时间、误差和疑点。

- nodes 以个人标识索引。source 为依据，aliases 为可能称谓，frontier 表示未知边界。只有显式连接才跨楼层或参考系。可度量位置给 point、frame、floor、error。
- edges 逐条给 id、from、to、source，按已知程度提供 direction、distance、width、height、support、bearing、slope、rise、turn、open、directions、methods、capacity。量可以是单值或上下界。相互排斥的说法用 claims 中同一争议键的不同取值区分。doubt、until 和 conjecture 保留不确定性。猜测不能接出实体路线。
- areas 声明本人确认连续且凸的局部区域，给 id、source、bounds、anchors、frame、floor。由同一参考系内的锚点推导局部连接。未知或非凸空间不靠直线补齐。
- party 描述本人估计的 kind、pose、method、formation、people、mass、方向、组合和 speeds。forbidden 限定不可进入的个人地点或连接。changes 限定可考虑的变换。边的 change 和 requires 只生成前提，其时间由 action_time、turn_time、wait 给出。共同移动按最慢者估计。preference 可取 fewest_changes。
- [搜索](search.gd)按有向非负代价展开。同一方向、姿态、队形、组合、首段与证据分支下，保留仍有代价或条件差异的候选。预算按展开数计。partial 携带 next，继续用 `resume_query(id, generation, next, budget)`。routes、known_prefix、unlocated、no_known_route 都只描述本人材料。空估时表示未知。没有 E2 提交号、全图距离、真实入口或隐藏失效通知。

## 从选择到行动

离座搬运时，[投影](projection.gd) 沿已读取的席位及宿主变换把原节点转为世界姿态，再乘独立搬运物的相对变换，最后截取当段。人物仍在原局部坐标系运动。既有附着物随宿主进入扫掠，独立物品使用自身实体轨迹。原位不符时退回 `displaced_cargo`。

独立搬运物从搬运者原起点和转向节点推导偏移轨迹，再截取当前区间。挂起时保留原轨迹，续行只平移时间。E3 将 E4 已算出的同伴和搬运物路径给 E2 预测结构接触，实际提交沿同一轨迹截断。

**联合行动的本人决定。** 由 D1 按 C2 出勤和任期审批，见[本人决定与持续行动](../runtime/README.md#本人决定与持续行动)。D2 的通路评估可以描述队形，获准预留本身不能移动任何人。E3 每次向 E4 请求共同运动时都要先取得 D2 核对的有效范围。E4 的运动入口以 `joint_duration` 按同名方法、队形、实际距离和成员间距给出微秒时长，可叠加方法的 `action_time`（微秒），原地操作也需要正时长。缺条件或超过局部范围返回 0。E3 据此安排联合入离座。E4 在不同宿主下把间距换算到世界空间，使用现场条件确定能走到哪里。人员不得作为独立散件装入 `cargo`。普通入离座申请不能自填 `passive` 或 `suspended` 绕过人员条件。被搬运的伤员由救助动作按真实承担关系交付，随车或受力造成的位移另依实际挂接或碰撞处理。

个人端给出路线依据、方向和限制。现场端只接受当下可定位的动作。D2 和 E3 提供 method、formation、direction、resource、from、to、samples 及有效授权。E3 用 participants 和 together 向 E4 交同一时段的成员轨迹。D1 只收意图、协作范围、个人风险上限及期限。入离座的细分路段和起步改期由引擎处理，不能要求角色签署时间点。独立搬运物用 cargo 提供 id 和相对主体的 local 变换。当前交接点必须与实物一致。换宿主时两边终点的世界变换必须吻合。

**改道权限**　已选方法内的 gates 给各时刻可辨识的候选落脚点。cells 给已定位的凸区域、房间、宿主和范围。路径逐段限制在区域内，起终点不移动。跨房间默认返回原决策角色。C1、C3 经 D1 的角色绑定签发入口提前登记 action、revision、limits、advance、until。choice 用 action 和 delegation 引用。D1 比对原范围并去掉调用方自填的授权。原 scope 和 variation 必须保持 goal、method、party、constraints、entry、exit。额外房间须在原 known 及授权 rooms 内，出入口已知且可定位，delay、risk 均在上限内。换任、过期或被更新的授权不能继承。引擎更换调度票据不改变本人的授权修订。D2 仍须独立授权。详见[许可](../action/consent.gd)和[局部路径](corridor.gd)。

**通行与提交**　[现场输入](projection.gd)按精确截面领取。[几何请求](geometry.gd)合并同一请求各页，只对完整覆盖的实际曲线采纳 hold。末页有缺口时，[现场计算](attempt.gd)重新求证原范围内更短的连续段。共同参与者有单独的支承测量。先判实际能到的范围，再处理后续限制。[条件计算](conditions.gd)对同刻限制保留原因，不按对象顺序分配资源。

| 状态 | 消费方式 |
| --- | --- |
| clear、boundary、prefix | 整段成立、新支承前的分界或可确认的前段。D2 只按完整申请授予。E3 只提交对应真实曲线，X4 缩短共同区间后各方重新取得依据 |
| blocked、conditional、decision_required、location_required | 分别代表证实受阻、另有前提、需原角色选择和缺少现场定位。决定是否改变方法归角色 |
| pending、partial、missing_basis | 未算完、覆盖不足或缺正式材料。E3 保留未走部分，相关条件变化后由引擎复核续办。原许可不续期。等待不产生虚构接触 |
| obsolete、cancelled、forbidden、invalid_request | 过期、撤销、越权或请求有误。只交原负责方。旧答复不重启动作 |

**新支承**　E3 在取得新支承前保留已走位置。E2 按贡献组先做 G3 的空间复核，再对尚能生效的同轮变化核对原方声明的取得条件。若新落脚与支承失效精确同刻且无更早因果，拒绝本次取得，保留独立结构后果和此前已生效的位置。已在途中或已通过的事实不倒退。既有支承的后续失稳、人员受伤由原负责方处理。

## 续取、撤回与保存

[现场工作](site.gd)按用途、主体、工作、代次、局内时刻和提交点绑定。原请求 `resume_query(actor, id, generation)` 只能续同一依据。不同内容必须换代。cancel 结束旧工作。采用用 adopt 留来源和更正引用，原记录不改。个人端同样保留自己的记录，取消只需 id、generation。

[X2](../runtime/session.gd)在共同边界保存各方语义进度。个人搜索保存未展开集合和已交材料。现场保存原请求、有效时间、依赖版本和已采用证明引用，恢复后按新运行重取几何。G3 临时端口、旧授权、重建缓存不写成角色记忆。历史只读原记录。方法内容、成员、时间或投影版本不兼容时拒绝替换当前局，原存档不改。

本次交付覆盖 E4 供给和入离座相关调用。角色如何得到个人材料、真实决策模型何时授权、关卡内容生成、受击后伤损演进、其他动作和玩家呈现仍由对应模块负责。

## 救援组合通行

[E3 搬运](../action/rescue_motion.gd)按实际动作提供主动人员、被动受助者、姿态、队形、路径和持有装备。失能者不作为行动能力来源，仍占据空间。悬抬时支承点随承载者计算，所有实际质量只计一次。复核后仅提交可达前段，暂停和中断保留位置。见 [H4](../health/README.md)。

## U1 步行路线的个人依据

[个人路线](personal.gd) 的查询仍属 C4。用于行动时，查询须引用本人的 package 与 term。C4 在原端口 adopt 后以 adoption 取回 reference、adopted、query、query_generation。该依据只说明哪份结果在何时被采用。本人仍需明确选择其中一条路线或已知前缀。

C1 或 C3 的当次决定凭据将选中项放入 known。个人引用 personal_route v1 含上述四项、候选集合 set 和 index、actor、term、role、post、purpose、work、generation、package、revision 和 until。D1 在记录行动时从 B3.route_basis 取该包的个人空间材料，E4.chosen_route 仅重建选定连接，保留误差、未知项和前提。旧历史缺采纳时刻时仍可阅读，不可作为新的行进许可。

可定位且已满足前提的连续段才属于可执行范围。未知边界、不同参考系和缺少端点只供判断。本人的完整候选终点必须带有已知 exit_zone 才能申请对应区域的交接，当前位置已在区内也要有该依据。实际抵达由 E3 与 E4 现场通行确认。S4 沿原包、原签名及采纳时刻核，不依赖当前是否仍记得该事。独立行进见 [E3.walk](../action/README.md#u1-独立步行)，真正离场见 [U1 未完交接](../../openspec/changes/archive/2026-12-24-define-battle-extraction-and-unit-continuity/tasks.md)。

[出发简报](../memory/README.md#u1-出发简报)提供可定位的己方撤离点。只有本次个人材料包含该锚及已知路线，才能把它作为交接终点。地点别名只用于查找，不补出连接；跨场资料不能连接到本场撤离点。车辆协作见 [D1 签署依据](../action/README.md#u1-车辆撤离的个人依据)。


E4.motion.walking 按方法、队形和实际距离给出版本、整边微秒、授权半径与粗分段上界。distance 是探查距离，不能用它代替可走距离。实际体积放不下时，G3 只向执行方回 shorten，E4 在原权限内收短到可实交的前缀，最小间隔仍不足时等待依据。D2 预约和真实越权保持原有语义。身体限制统一由 Rules.can_use 判定，恢复时沿原同点读取，不开放运行中的现场权限。

E4.motion.travel(cut, motion) 只收本次实际行动。同行者及随身物随本组提交。对独立搬运物，E3 以 E4.motion.carried_paths 同点复用 Projection.group 和承运原曲线。其他在途者由 G3 沿受限排程用途取得，不能由调用者填写预测或把它交回个人认知。
