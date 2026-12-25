# G6 · 对局资源与客户端目录

[客户端目录 v1](客户端目录.md)按内容身份向 X4 交本次定义，向 G2 交分批或同步画面资源，向 G1 交本机偏好。开局的几何、感官、物件、行动与模型仍按各自声明冻结。

[感官档案](sensory_catalog.gd)按同一份几何编号、版本与部件键提供外露特征和介质比例，冻结出勤者的感官能力、时间和注意参数。E2 按 [B2 内容约定](../perception/README.md#内容约定-v1) 读取本局冻结资料。G3 只处理几何，B2 决定实际察觉。

[模块进度](../../模块概要设计/模块概要设计.md#模块进度依据) · [G3 消费方式](../spatial/README.md) · [前移范围](../../模块概要设计/跨模块交接.md#几何资源)

**本次交付**　G6 为 G3 提前提供版本化几何的读取、坐标转换、部件解析和恢复核对。代码在 [geometry_catalog.gd](geometry_catalog.gd)。场景编辑、资源生产、其他美术与存档文件职责仍归 G6 后续开发。G3 不读取原始文件。

## 谁提供，谁能修改

| 环节 | 提交与消费 | 不成立时 |
| --- | --- | --- |
| 内容装载 | E1 将本局 `modules.G6` 交 `install`，按标识和版本建立本次运行的目录 | 拒绝缺文件、重复版本、非法坐标、退化或不支持的形状。E1 保留原局 |
| 形状选择 | E2 提供实际 `geometry` 与 `pose`。G3 用 `resolve(ref, pose)` 得到独立的米制部件副本 | 缺版本、部件、姿态或变换时报告原因。不得拿较新版本、贴图或空盒替代 |
| 动态变化 | H2、H3、E5 等各自决定构件变化，由 E2 按既有授权发布。G3 重取该版本的部件 | 本局实例不能改变源文件。新增轮廓由内容方发布新版本 |
| 保存与恢复 | `capture` 交格式及逐项内容摘要，`revision` 给本局目录标识，`restore` 比对原版本内容 | 同名同版本但内容不同也拒绝恢复。旧目录随原实例关闭 |

## 格式 1

`modules.G6` 为 `{format: 1, assets: Array}`。每项可为内嵌定义或 `{file, id, version}`。外部文件为 `res://` 下的 `.g6`，由 `FileAccess.store_var` 存放单个纯值字典，读取禁用对象反序列化。导出时须将所引用的文件随内容一并交付。文件内外的标识和版本必须一致。

- 定义含非空字符串 `id`、整数或非空字符串 `version`、非空 `parts`。字符串版本与数字版本不互换。只允许可保存的值。
- `meters_per_unit` 默认为 1，`axes` 默认为单位正交基，`origin` 默认为零。单位换算只在 G6 做一次。形状顶点位于部件系。部件 `local` 是源坐标下的刚体变换，原点转换为 `axes × ((local.origin − origin) × meters_per_unit)`，基为 `axes × local.basis`。统一后 Y 向上，前向为负 Z。
- 每个部件有唯一 `id` 和 `shape`。可带 `local`、`poses`、`uses`、`mutable`。姿态集合为空时适用全部姿态。部件用途为空时沿用实体允许的用途，否则只取交集。局部变化需要显式声明 `mutable = true`。

| 形状 | 定义和含义 |
| --- | --- |
| `box` | `size: Vector3` 是三轴全长，原点在中心 |
| `sphere` | `radius` 为正半径 |
| `capsule` | 沿局部 Y 轴，`span` 是两端球心间距，总高是 `span + 2 × radius` |
| `triangle` | `points` 为三个不共线顶点。表面没有厚度 |
| `convex` | `points` 与 `faces`，面由按周界排列的顶点下标组成。使用封闭凸体，凹体按多个部件提供 |

## E2 引用

参与查询的 `geometry` 带 `id / version / physical / uses`。`physical` 表示实体是否有物理轮廓，`uses` 列感官传播用途，如 `light`、`sound`。可用 `static` 标明索引类别。纯关系节点和装饰仍提供版本，显式声明 `physical = false` 且用途为空。`node = true` 表示只传递坐标的关系节点。

`disabled` 是停用的可变部件标识列表，`transforms` 将可变部件标识映射到替换用的完整米制局部 `Transform3D`。前者可以表达墙体局部消失，后者可以表达门扇已经转到另一位置。两个离散姿态不能凭空生成门扇途经的轨迹。需要连续过程时，由实际动作方提交分段运动，经 E2 交到 G3。

## X3 本机推理资源

[G6.begin](entry.gd) 在可玩对局准备时冻结 [model_bundle v2](model_catalog.gd)，只给 X3。分别冻结旧版与协同版，辅助缺件不取消必需组合。新局取获准组合，续玩核原编号与版本。安装、平台或版本不符退准备方。历史不查安装。具体资产、内存和失败反馈见 [X3 发行与就绪](../inference/README.md)。本项不改变车辆、医疗、行动或弹道资源。

### H5 外场与 H2 材料

[传播包](propagation_catalog.gd)可在 `field` 内明确给出 `heat`，单位为每单位场强每秒每立方米的材料作用量。配置时它与每阶段场强的乘积均须为正且有限，修改须随传播包升版。省略后不产生材料损伤。消光、入舱转换、持续时间和热作用互不推导。H2 按 [建筑材料包](building_kit.gd) 已有的 `cell`、`work`、`energy_step` 计算局部后果。

## R6 工作区接入

G6.sensory_parts v1 只对 E2 开放原几何解析，按实际引用、内嵌形状和姿态核表面。G6.visibility v1 经 X4 绑定 E2，只交位置精度、方向档距和表面开关。B2 保留自身披露规则，退出几何申请。缺必要介质退原序，不当透明。

[共同切换及并行归属](../../openspec/changes/archive/2026-12-24-fix-runtime-dependencies-and-access/tasks.md#r6-实施依据) · [跨模块交接](../../模块概要设计/跨模块交接.md#x4-归档后第一批修复)


## U1 步行方法

modules.E3.walking 以方法名对应 modules.E4.methods，沿用 E3.version。单人、单步骤 walk，允许声明方法与步骤资源、专业能力、风险与信号，不接载位或物料扣除。E4 提供实际速率、步行队形及授权半径。缺少同名通行方法、队形不合法或不能给出有效行进时间时由 G6 退回内容方，不能临时补默认速度。见 [E3 步行](../action/README.md#u1-独立步行)。

## 人员目录

G6 通过 `modules.G6.personnel` 冻结版本 1 的专业、任职资格与依据。资格代码对应 `revision / profession / skill / scopes`。范围可引用 `family / model / method / version`，组织资格用 `post`。目录可保留本局没有装配的方法，作用范围须与实际方法版本及原证重合。用于本局的 `practice` 项必须引用已装配的同版方法，含 `step / window_us / baseline_us / levels`。`step` 指定采用准备时间的设备或载具工序，省略时为第一步，行驶与牵引步骤保持自己的时间规则。每档用递增的 `completions / work_us` 与 `duration_us` 定义。可用 `context.duty` 限定任务，未指定 `context.duty` 时规则可用于任意任务，定档仍按当前实际任务匹配履历。

`succession` 按岗位保存指定成员、后备成员及其资格和顺位、代理和回应时限、主管、通道与是否允许失能代理。每个指定或后备成员需在 `documents` 中填写本人的开局应急简报编号。G6 按 E1 的局内人员与稳定身份检查原件，要求 `carrier` 对应本人出勤配置中可以显示的实际媒介，C2 保留规则页并通过本人档案查阅。C2 按出勤给候补本人开放应急文书，D1 核指定、联系和实际读到的通知。代理职权按岗位 authority 与 acting_rights 取交集。[任期与命令](../command/README.md)列出代理仍在任、离岗及交还的不同处理。

C2 从分支锁定的人物原档读 `qualifications / practice`。敌方出勤的初始档案取 `modules.C2.opposition_profiles`，键为稳定人员编号。资格原证含 `code / catalog_revision / profession / skill / scopes / revision / since / until / source`，其中时间均沿战役微秒。目录未包含的旧证仍保留。不通过目录补授旧证没有的范围。C2 把符合原证与目录范围的记录投影到 E2。D1 在所用工序开始、续办和提交前取得有效证据，E3 在首次正式开始准备时冻结个人计时档。C2 依据 E2 已成工序确认实践，由当前战役分支保存。旧档按 X2 识别的模块与世界声明组合，先核原回执，再由 C2 为可续玩候选追加资格事实。完整变更状态见[实施清单](../../openspec/changes/archive/2026-12-25-define-command-responsibility-and-succession/tasks.md)。
