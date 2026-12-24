# 单机战略游戏的引擎架构初评

2026-12-18 · 选型前讨论稿 · 仅服务本作。多人、社会模拟和通用引擎产品不计入当前收益。

**建议先试现有 Godot 承载独立的战场模拟。** 先借用已经集成的编辑、渲染、输入、音频、物理与空间查询。只为会影响指挥体验的差异补规则。暂不维护引擎分支，也不预先引入第二套实体框架。Unity、UE5 保留作对照，未比较三者在相同场景下的耗时、内存或总成本。

## 先分清谁决定什么

| 玩家遇到的事情 | 现成能力可以做什么 | 本作必须掌握什么 |
| --- | --- | --- |
| 连长暂停时班长的推理返回 | 引擎暂停画面和物理，推理后端返回计算结果 | X1 给出有效时间，X3 只在剩余时间走完且依据仍有效时交付。E1 在读档时换运行实例 |
| 甲听说楼梯断了，乙还不知道 | 现成寻路可复用空间与按次过滤 | E2 记真实现状，B3 记各自知道什么，E4 按已知条件规划、按现场条件执行。B4 限制玩家所见 |
| 车载电台受损，甲没有回复 | 物理查询给出接触，设备可作为独立对象 | H3、E5、H4 判断部件和人员后果，E2 只确认变化一次，B1 判断送达。连长无额外证据时不能看到原因 |

这里的“独立”指规则可以脱离画面验证。可以在同一进程直接调用。先避免场景节点、实体库和模拟代码各保存一份相互覆盖的状态。

## 开源复用顺序

| 能力 | 首次选用或对照 | 什么时候才值得加成本 |
| --- | --- | --- |
| 场景、编辑器和通用服务 | 先用 Godot。需要原生代码时可通过 [GDExtension](https://docs.godotengine.org/en/stable/engine_details/engine_api/custom_modules_in_cpp.html) 接入 | 热点有复现、原生扩展仍受接口限制，再评估编入引擎或维护补丁 |
| 刚体、碰撞与导航网格生成 | 本地源码已有 [Jolt 接入](../../Godot/modules/jolt_physics/register_types.cpp#L59) 与 [Recast 调用](../../Godot/modules/navigation_3d/3d/nav_mesh_generator_3d.cpp#L457)。[Jolt](https://github.com/jrouwe/JoltPhysics) 处理刚体和碰撞，[Recast](https://github.com/recastnavigation/recastnavigation) 生成可走区域 | 仅在特定查询、更新或同步确实受限时独立接库。使用 Recast 不能推断已接入完整 Detour |
| 实体与关系 | 先测简单的实体、部件、关系记录。候选 [Flecs](https://github.com/SanderMertens/flecs) 能表达实体关系 | 只有实体遍历、关系更新或调度确为瓶颈才做同场对照。若采用，明确哪些事实由它存储，避免逐帧双向复制 |
| 推理 | 沿用已有 [MLX](https://github.com/ml-explore/mlx) 记录为本机对照。需要其他部署路线时再验证 [llama.cpp](https://github.com/ggml-org/llama.cpp) | 同一模型、同样输入与画面负载下比按时且正确的决定。模型格式、硬件支持和权重许可另核 |
| 破坏 | 先用可改变通行与遮挡的构件状态。需要物理断裂时再看 [NVIDIA Blast](https://nvidia-omniverse.github.io/PhysX/blast/) 的低层与工具层 | 先验证目标平台编译、资产制作和物理衔接。碎块若不改变行动或感知，可留在表现层。未在本机验证 Blast |

大型引擎也有推理接口，例如 [UE 的 NNE](https://dev.epicgames.com/documentation/en-us/unreal-engine/neural-network-engine-in-unreal-engine)。选型更值得比较的是做完同一个玩法要维护多少东西。记录接入与升级工时、额外维护的状态、改动波及的模块、制作关卡的步骤，以及同机运行开销。单独拼装开源库也会带来工具和维护成本。

## 模型调度

**模型调度有实际成本。** [同一组离线数据](../zero-hour-dispatch/metrics.md#L147)中，每个 10 秒片段有 20 次快选及 2 次完整指令。两个片段共 44 次前台请求。规则去重时 0 次过期、24 次按时答对。每段另加 2 次 E4B 整理后，9 次过期、20 次按时答对。已复核旧记录，没有重跑模型。样本没有叠加画面或完整模拟，不能换算最大兵力。

