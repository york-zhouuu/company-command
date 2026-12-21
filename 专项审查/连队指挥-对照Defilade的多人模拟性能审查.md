# 《连队指挥》对照 Defilade 的多人模拟性能审查

2026 年 12 月 21 日 · [《连队指挥》main 版本 7970dcd](https://github.com/york-zhouuu/company-command/tree/7970dcdbd0020c333b4824a988ac9f21d895626c) · [RBGames 开发者原帖](https://steamcommunity.com/app/5246700/discussions/0/569305916520853323/)

**已经存在同类 CPU 开销，最值得先处理的是个人观察对同一份世界数据的重复工作。** 当一批角色同时观察，世界变化越频繁，每个人需要重建的空间资料就越多。附近建筑越密、部件越多，每条视线需要排查的物件也越多。这些工作在调用任何决策模型之前就会发生。

尚未发现正式工程已经实现 Defilade 描述的逐人枚举 26 个掩体位置的选择器。[正式入口](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/README.md#L5-L14)已有感知、几何和部分行动执行，[行动选项、角色判断与推理调度](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/模块概要设计/模块概要设计.md#L96-L114)仍待接入。文中数字来自原帖或源码中的循环和常量。没有运行游戏、模型或性能测试，不能据此给出帧率、最大人数或实际耗时排名。

| 开发时优先看哪里 | 为什么会贵 | 保留什么，先省什么 |
|---|---|---|
| 个人观察与世界快照 | 多人查看同一时刻，每个观察时段都可能重新取全体实体、建一次空间索引 | 保留个人观察结果，复用同一时刻的只读几何 |
| 视野范围与遮挡 | 大查询会遍历全体实体外框。每条有效射线又遍历一遍附近部件 | 采用[二维粗筛，三维精判](#xz-filter)，先找可能相关的部件，再判断高度、遮挡与材质 |
| 移动物与补采样 | 附近移动幅度最大的部件能提高其他物件的采样密度。相同的采样缺口可能重复处理 | 保留能短暂遮挡视线的变化，合并相同补查 |
| 同时移动与声响 | 运动计划彼此比较，多条同时发生的声音还要相互判断遮蔽 | 先找可能相互影响的人和事，保留真实的相遇时刻和短暂线索 |
| 一帧中的集中工作 | 有事件才处理，仍可能在同一时刻集中处理很多人的观察、通信和记忆 | 让重复计算更少，保留同一时刻的一致结果 |

## 一、开发者究竟在解释什么

RBGames 在 12 月 16 日的[说明帖](https://steamcommunity.com/app/5246700/discussions/0/569305916520853323/)回应了玩家希望增加 4 对 4、5 对 5 对战的要求。即使两边都是真人指挥，游戏仍要为大量角色处理环境判断和动作。调低画质不能直接消除这些 CPU 工作。开发者说，当时连 2 对 2 的负担都已经很大。

以开发者的简化例子来说，一个位置涉及两件不同的事。角色在较低姿态下能否被遮住，换个姿态后能否看见目标。若一个人把 26 个位置都检查一遍，需要做 52 次判断。若 500 人各做一轮，就是 26,000 次。**这个数的单位是一轮覆盖判断的次数。** 原帖没有提供每人多久重选一次、每个检查内部要做多少次几何运算、实际用时或 CPU 占比，也没有说每帧全员都会这样做。

最容易低估的是环境变动。原本在两人之间的车开走了，即使两人都没动，视线也可能改变。再加上房间、楼层、可破坏物体和共同动作，根据静态地图算一次就长期沿用会产生错误。在一个区域内同时发生很多变化，重新判断可能集中在很短的时间里。

[同日的 v0.1.243 性能更新](https://steamcommunity.com/games/5246700/announcements/detail/670636908128240097)提到降低远离屏幕的士兵开销，并在大场面拖慢帧率时自动减负。[更新原文镜像](https://steamdb.info/patchnotes/27443226/)没有披露具体省掉了哪一步，也没有给出改完后的毫秒数。不能据此认定开发者停止了镜头外角色的判断。

## 二、我们的角色什么时候会占用 CPU

[每帧入口](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/battle.gd#L9-L11)推进[会话时钟](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/session.gd#L179-L187)，[调度器](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/agenda.gd#L303-L350)按待办、持续动作和到期时刻结清世界。随后[同步几何并处理个人观察](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/installation.gd#L91-L98)，再按[装配顺序](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/installation.gd#L287-L296)推进通信与记忆。

| 发生时机 | 真正执行的工作 |
|---|---|
| 有关工作结清时 | B2 个人感知遍历在场观察者，检查状态、领取本人反馈和新刺激。同一轮有重复保护 |
| 某人到达观察期限时 | 才进入该人的完整视觉采样、刺激辨认和注意分配。开始出勤、意识变化、关注结束等都可能影响时刻 |
| 同一时刻有多人到期 | 在同一次通知里顺序处理这些人。即使每个人都不常更新，也可能集中在同一帧 |
| 需要选择下一步时 | 将来 C3、C4、X3 才涉及候选和模型。现阶段可以先分析前面所有步骤的重复量 |

[个人观察期限](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/service.gd#L124-L181)和[下一次观察时间](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/service.gd#L218-L225)受个人配置与状态影响。[感知配置](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/README.md#L21-L28)由内容提供，不能把一轮结清、一次观察、一次角色决定和一帧画面视为同一个频率。

一个容易忽略的细节是，[新角色的首次观察期限就是出勤时刻](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/service.gd#L44-L73)。同一时刻出勤、周期相同的一组人，如果之后没有其他变化把时刻错开，就有集中到期的可能。一次出现卡顿与持续平均帧率偏低，需要分开理解。

## 三、最值得先改的重复工作

### 1. 一组人在同一个大厅观察，地图为什么需要反复建

假设甲和乙都看向大厅。两人的眼位和朝向不同，必须分别判断能看到什么。但是某一时刻墙、柱子、门、车辆各在哪里，通常可以用同一份几何信息回答。

目前有两条不同的空间读取路径。

- **当前现场**已有[按变化推进的索引](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/timeline.gd#L30-L64)，[索引更新](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/index.gd#L106-L138)只重建受影响的实体及其附属部分。这个能力值得复用。
- **个人时段观察**需要知道刚过去的一段时间发生了什么。它会走另一条更重的路径，不能直接拿现在的地图代替过去。

| 源码位置 | 已经发生的计算 |
|---|---|
| [观察时段划分](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/observation_access.gd#L91-L104) | 遍历两次观察之间的每条世界提交记录，逐条分段，并追加尾段。这里没有先看这条变化是否影响该人的视觉 |
| [每段视觉请求](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/sampling.gd#L65-L103) | 每段都带开始点和结束点，发起一次基本查询。覆盖不足还会补查 |
| [空间查询分发](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/endpoint.gd#L155-L179) | 带结束点的观察总是先取起点快照，先观察起点，再沿变化走到终点 |
| [构造临时索引](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/timeline.gd#L20-L28) | 每次新建空间索引，并把快照实体应用进去 |
| [世界空间投影](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/world.gd#L253-L264)与[历史读取](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/chronicle.gd#L158-L182) | 先取得世界状态，遍历实体编号，再分别取行和筛选空间字段。当前点会深拷贝实体表，过去时点还可能逐行重新经过所在历史分段的变更记录 |

**可以直接从代码推导。** 某人两次观察之间经过 K 条世界提交，正常完成、无补查和重试时，就有 K＋1 次基本视觉请求。若 N 人经过相同的时段，合计为 N ×（K＋1）次起点快照请求。即使 K 为零，仍有尾段。举例来说，100 人各跨过相同的 4 条提交，一轮就有 100 × 5 = 500 次基本视觉请求。这是算术示意，数字的单位是快照请求，无法与 Defilade 的位置检查直接对比。

因此，地图另一端一项对甲没有实际视觉影响的变化，也可能让甲多处理一段。先按全体记录切段，再按每个人重取世界，容易使人数、世界变化频率和地图规模彼此放大。

**优先建议。** 同一局、同一有效时刻、同一提交序号、同一几何版本的空间数据可以复用。历史底图保持只读，每次向后推进的变化放在各自临时视图里，避免甲的查询推进了乙的时间。先复用相同起点，再按实际依赖减少无关切段。时间连续而提交序号相同的两点也可能有不同的运动位置，[现有插值](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/world.gd#L226-L247)必须保留。

个人眼位、方向、感官条件、注意、授权、实际察觉和记忆继续各算各的。共享一份几何不等于全班共用一份视野。

### 2. 已经用了空间网格，为什么还会遍历全部外框

[空间索引](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/index.gd#L5-L35)每格边长 8 米，统计的是横、纵、竖三个方向的格数。一个包围盒覆盖超过 512 格时，格子清单返回空。[附近查询](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/index.gd#L50-L88)在这种情况下改为遍历所有已登记的实体外框，再根据是否相交筛选。特别大的物件也会进入每次都要考虑的单独集合。

[视野的初步范围](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/observation.gd#L25-L48)由眼位移动范围向三轴扩大。方向筛选在后面的部件采样里才发生。由此得到一个很具体的边界。

> 若请求半径达到 32 米，查询盒每个方向的跨度至少 64 米。当前格子计算把两端都算入，因此每轴至少 9 格，合计至少 729 格，超过 512。此时会走全体外框筛选。半径更小也可能因位置、移动或旋转提前超过限制。

32 米来自当前公式，是触发全表筛选的充分条件。正式内容的视距还要看[角色配置与查询限制](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/endpoint.gd#L69-L95)。外框筛选只是在判断谁可能相关，后面仍会过滤，不能说每个角色都对全图做精确碰撞。

<a id="xz-filter"></a>

#### 二维粗筛，三维精判

**先按地面位置找出可能相关的物件，再用高度和真实形状判断视线能否穿过。** 这项建议只改变 G3 寻找候选的办法，沿用三维世界、运动轨迹和现有个人感知规则。当前代码仍按三维网格查询。

[项目坐标约定](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/README.md#L31-L35)用 X、Z 表示水平位置，Y 表示高度。大部分地面活动适合先从平面上找附近对象。人物在二楼、车在楼下、桥下有人时，俯视图上的位置可能重合。平面上看着很近，仍可能隔着楼板。

这和推荐系统先召回、再精排的思路相似，都把贵的计算留给较少的对象。区别在于[几何粗筛必须保守](https://developer.nvidia.com/gpugems/gpugems3/part-v-physics-simulation/chapter-32-broad-phase-collision-detection-cuda)。可以多留一些候选交给下一步，只有确定不可能相交的对象才可剔除。不能按距离只留最近几件，一堵更远的墙也可能正好挡住视线。

**32 米视野的变化。** 仍按每格 8 米，假设观察者静止，眼位位于网格单元中心，查询范围没有额外移动或转动扩张。下表只比较覆盖同样水平范围时，查询外框在两种网格上占多少格。

| 视野半径 | 三维网格覆盖数 | XZ 平面网格覆盖数 | 对查询的意义 |
|---|---:|---:|---|
| 16 米 | 5 × 5 × 5 ＝ 125 | 5 × 5 ＝ 25 | 两种都在现有 512 格上限内 |
| 32 米 | 9 × 9 × 9 ＝ 729 | 9 × 9 ＝ 81 | 三维查询退回全体外框筛选。二维方案沿用同一上限时可以先查附近 81 格 |
| 64 米 | 17 × 17 × 17 ＝ 4,913 | 17 × 17 ＝ 289 | 二维仍可局部查询，但每格内可能叠着多层物件 |
| 128 米 | 33 × 33 × 33 ＝ 35,937 | 33 × 33 ＝ 1,089 | 两种都超过上限，远距离还需更大的区域格或分层索引 |

729 是三维查询盒的理论覆盖数。[当前实现](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/index.gd#L24-L35)会在枚举前检查上限，超限时改走[全体外框筛选](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/index.gd#L74-L88)，并没有实际逐个查完 729 格。81 格中也可能包含不同楼层的许多物件。因此覆盖数相差九倍，不能推导出耗时缩短九倍。

**建议按下面的顺序处理一次观察。**

| 阶段 | 引擎做什么 | 哪些情况必须保留 |
|---|---|---|
| 地面粗筛 | 按物件整个外框在 XZ 平面的投影登记覆盖格。查询时取相交格里的对象并去重，沿用[静态和动态对象分开维护](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/index.gd#L50-L67)的做法 | 长墙跨过多个格子，不能只登记中心所在格。超大物件要有单独的查询入口 |
| 高度筛选 | 用候选物件的最低、最高 Y 与查询体的高度范围比较。已有明确视线时，可按这条线穿过相应格子时的高度区间进一步排除 | 楼层编号可用于分组。楼梯、坡道、天井、挑空大厅和跨层物件仍按实际高度与开口处理 |
| 三维精判 | 对目标表面采样，再沿每条视线穿过的格子缩小遮挡候选。按[真实形状求交](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/geometry.gd#L193-L224)，保留[材质与厚度的累计影响](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/sensory_view.gd#L83-L105) | 窗框可能只挡住一部分，半透明材质可能叠加。边界擦过或精度不足时保留候选与不确定性 |
| 个人辨认 | B2 结合眼位、朝向、亮度、距离、辨认能力与注意力，形成[当事人实际察觉的内容](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/senses.gd#L86-L143) | 可共享同一时刻的场景几何。空间粗筛得到的候选清单只在引擎内部使用，不能直接交给个人地图或决策模型 |

以车站为例。甲在一楼大厅，乙在二楼栏杆旁。二维查询先把乙所在区域纳入候选。若中间是完整楼板，三维求交会发现遮挡。若中间是挑空大厅，甲可能看见乙，却仍然需要通过楼梯才能到达。[跨层通行需要已知连接](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/traversal/README.md#L37-L41)，视线能通过的地方未必能走过去。

**移动时要覆盖整个时段。** 车辆从视线前驶过，两端都可能在视线外。粗筛应覆盖车体在中间经过的位置、转动扫过的范围和附属部件，保留[时段内的临时位置](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/span.gd#L32-L40)。只取起止两帧，可能漏掉短暂遮挡。

优先把这套分工用于大范围地面观察和单条视线的候选筛选。若多层建筑使同一平面格过密，可以再按高度分段，或在局部用包围盒层次结构（BVH）逐层排除不相交的物件。竖直方向为主的运动、坍塌与实体碰撞仍可沿用三维索引。这样既能利用地面场景的特点，也保留不同空间问题各自需要的精度。

### 3. 一条视线要付出多少计算

这里最接近 Defilade 帖子里的问题。两款游戏统计的对象不同。Defilade 讨论可选择的位置，我们在 G3 里看到的是用于判断遮挡的几何部件。一栋楼的墙、门和其他部件可能分别进入候选。

1. [局部查询](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/span.gd#L72-L87)得到符合用途且外框相交的部件。移动的物件还要纳入该时段的临时位置。
2. [按部件找接触时段](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/observation.gd#L56-L78)，在相应时刻检查可能看见的表面。[几何代码](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/geometry.gd#L226-L240)会考虑顶点、面中心等位置。
3. [产生视线](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/observation.gd#L84-L115)时再考虑中心、边和投影，排除视角外、方向重复、没有命中目标表面的情况。
4. 每条留下的视线都会进入[遮挡计算](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/observation.gd#L131-L147)，再次遍历附近的候选部件。先排除目标自身和不相交的外框，才会做[几何变换](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/geometry.gd#L7-L17)与[精确裁剪](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/geometry.gd#L193-L224)。相交段还要排序，并按[遮挡材质与穿过的厚度](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/sensory_view.gd#L83-L105)计算透过程度。

**密集场景中，每个人的成本也会增长。** 一次局部检查若有 C 个候选部件，所有候选合计形成 R 条需要核对遮挡的视线，这一步要进入约 R × C 次循环。若平均每个候选贡献的射线数相近，候选翻倍，这部分工作接近四倍。这里算的是循环规模，精确求交次数会因外框过滤而更少。

这解释了为什么“同样是一个连，集中在一栋楼里”和“分布在空旷的多个区域”可能差别很大。人数决定多少人要看，环境密度决定每个人看一次有多贵。

建议用视线实际穿过的网格或分层包围盒先找可能遮挡的部件，复用同一时刻同一几何姿态下的顶点和法向。不能盲目在第一处命中就停止，半透明材质需要累计，门边露出的一小块表面也可能是真正可见的部分。

### 4. 一辆车经过，为什么静止的墙也会被多看几次

[运动量计算](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/index.gd#L181-L198)考虑了平移与转动造成的位移。[观察代码](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/observation.gd#L56-L78)先取观察者与所有候选部件中最大的运动量，再用这个数除以采样间距，决定各个接触窗口加多少时间采样。

这是有道理的。甲和目标都没动，车仍然可能短暂挡住甲的视线。成本问题是，移动量大的车即使只影响大厅一侧，也可能抬高其他方向的采样数。代码有 2,048 的采样分段上限，超过后会记为覆盖缺口。这个限制作用于一个接触窗口，不能当成整帧预算。

此外，[没有取得表面样本](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/observation.gd#L116-L129)或精度不够时，会产生缺口。[B2](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/sampling.gd#L76-L100)对每个缺口再用一半的间距补采，时间跨度足够时切成两段。本轮补采留下的缺口会被记录，这里没有无限递归。但同一时段的多个部件有可能产生相同的补查请求。

先做低风险的一步，在同一人、同一授权、相同观察条件和原始时段内，合并完全相同的补采请求，分别保留缺口归属。进一步缩小动态影响范围时，要同时考虑观察者、目标、运动遮挡物以及它们在整个时段扫过的范围。只比较两端位置会漏掉中间短暂经过的车。

## 四、哪些成本会在同一时刻叠加

| 已有路径 | 在什么情况下放大 | 应如何理解 |
|---|---|---|
| [声音和震动](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/chronicle.gd#L248-L261) | 先按感官、发布时间、收件人筛选，再逐人计算[刺激与本人移动时段的交集](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/stimulus_contacts.gd#L23-L95)。非身体刺激满足条件时还会[分时段查传播路径](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/senses.gd#L174-L225) | 已经跨过时序与权限筛选。大量同区公共刺激发生时，仍可能被多人分别处理 |
| [个人注意力](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/attention.gd#L99-L129) | 时间相交的线索被分段，再由[声音和震动掩蔽](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/attention.gd#L16-L44)逐一比较同时存在的其他线索 | 同一小段里声响越密，比较增长可能超过线性。保留实际可听范围和时序，再按感官种类减少无关比较 |
| [同时移动](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/action/occupancy.gd#L388-L416) | 一个动作逐一收集同组其他运动计划，E4 又按[每个候选走法](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/traversal/attempt.gd#L149-L165)检查[可能相关的同行轨迹](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/traversal/attempt.gd#L24-L44) | 这里只涉及已接入的部分现场动作。相同负责方的一批动作若都走到这步，彼此收集计划的次数会随数量平方增长 |
| [实际可走多远](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/traversal/attempt.gd#L113-L146) | 受阻、边界等条件可能触发二分缩短路段，每次重新[检查净空、实体碰撞和参与者支承](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/traversal/attempt.gd#L46-L104) | 有效的共同时间缩短时，[调度器](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/agenda.gd#L207-L233)也可能要求再算。不能为省事让已受阻的人走到另一侧 |
| [个人地图寻路](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/traversal/search.gd#L40-L62) | 一个已确认的凸区域内两两连接锚点，每条边先复制区域信息 | 估算函数已提供，当前[正式的 C4 角色使用仍未接入](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/traversal/README.md#L5-L15)。不把未来的全员规划计入现有开销 |
| [建筑变化](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/physical_cut.gd#L150-L203) | 接入结构处理后，提交时先浅拷贝实体表，再判断是否有事。真正变化时还可能在[影响范围扩展](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/world/physical_cut.gd#L64-L90)里反复比较结构外框 | 活跃的建筑变化既有自己的成本，还可能使观察时段增多。不能据此说全楼每帧都会重新计算 |
| [装备与测量](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/equipment/equipment.gd#L237-L251) | 进入装备处理会先取快照和深拷贝。到期的[计数类传感器](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/equipment/instruments.gd#L34-L69)另查附近对象，再逐一判断[是否可达](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/queries.gd#L105-L142) | 只针对相应设备和测量配置，不能套在每件装备上 |
| [通信与记忆](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/memory/service.gd#L132-L169) | 逐人查消息、到期和记忆。即使消息队列为空，[分页请求](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/communication/service.gd#L83-L92)也调用[所有消息流的清理](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/communication/journal.gd#L76-L86) | 这是独立开销，与可见性计算共用结清时间。长局还要考虑[旧记忆更新](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/memory/experience.gd#L141-L185)和[感知记录的保存](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/service.gd#L241-L245) |

还有两处可直接省去重复工作的地方。每当[装配方绑定临时视觉读权](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/installation.gd#L205-L219)时，[个人权限表](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/personal_access.gd#L15-L21)都会扫描已有条目清理失效引用，可把集中清理与每次核权分开。每个成功查询的[分页](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/spatial/endpoint.gd#L198-L224)则先计算完整结果，随后才对返回条目切片，[B2 在本次调用里继续领完](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/perception/sampling.gd#L25-L49)。因此，把每页 128 条改成更小的数，不能直接限制这次几何计算的耗时。

## 五、哪些办法适合《连队指挥》

**先让相同的计算只发生一次，再决定哪些计算需要更低的精度。** 项目已经有按时间推进、区分静态与动态对象、按局部外框过滤、按个人期限观察等值得保留的设计。下面的顺序按代码证据和可保留的体验排列，未按实测耗时排名。

| 顺序 | 建议先做什么 | 不改变什么 |
|---|---|---|
| 1 | 同一时刻复用只读空间底图。当前时刻可用现有索引时就复用，历史视图隔离各自的增量，限制保留范围 | 不改变任一人的实际观察时间，不拿今天的位置补昨天的视野 |
| 2 | 合并相同的补查。处理完全不影响观察的变更时，保留时间顺序但省掉重复建图 | 不改变眼位、注意、照明、材质、遮挡或转身造成的变化 |
| 3 | 大范围地面观察先查 XZ 网格，再按高度缩小范围，最后按三维几何精判。按局部运动范围提高采样密度 | 不丢掉狭小开口、快速经过的物体或多层透光 |
| 4 | 减少无关队列清理、过期记录反复检查和同时移动计划之间的无关比较 | 保留资格复核、真实等待和已有承诺 |
| 5 | 同一时刻工作过多时，在不改变有效时刻的前提下拆分内部计算，结果齐备后再对外发布 | 不让先得到算力的人先知道未来，也不让先处理的一方占据本应同时裁决的资源 |

[每帧推进的限制](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/agenda.gd#L342-L350)在一个模拟边界处理之后才检查。[入口](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/game/runtime/battle.gd#L9-L11)的默认值为零。即使设为每帧一个边界，单次很重的多人观察仍在这一个边界里。盲目把所有人随机错开也会改变短暂线索出现时谁有机会看见。

### 屏幕外的士兵能否少算

镜头外的绘制、动画细节、界面排版可以按需减少。某处是否需要精确模拟，应由它有没有可能影响接下来发生的事决定。无关且稳定的区域可以延用此前结果，已经发生的移动、信息传递和持续变化要按模拟时间结清。[项目对模拟精度的明确约定](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/HudaMarkdown.md#L21-L43)

如果玩家把镜头从一排移到二排，一排仍应按原规则发现变化、决定和报告。否则玩家盯住哪个排，哪个排就更容易把事情办好，放手委派反而受到惩罚。

### 共享 Jev 能解决多少

共享权重解决模型重复装载，合批改善部分兼容请求的吞吐。两者都不会让空间快照、射线求交和通信清理自动消失。一条已经选定且仍然有效的行动可以继续由引擎推进，只有人物得到了值得重选的依据或约定期限到达，才需要考虑新的模型调用。[角色判断的边界](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/HudaMarkdown.md#L39-L43) · [已有独立推理数据](https://github.com/york-zhouuu/company-command/blob/7970dcdbd0020c333b4824a988ac9f21d895626c/experiments/zero-hour-dispatch/metrics.md#L147-L178)

**结论。** Defilade 的例子提醒我们注意每一次决定背后的环境计算。《连队指挥》已有多处开销会在多人同时观察时放大。当前最有把握的优化方向是共用世界几何，保留个人认知。既有证据没有给出真实场景里多少人同时到期、多少部件进入每人的视野、查询实际耗时及渲染争用，不能断言目前比 Defilade 更快或更慢。
