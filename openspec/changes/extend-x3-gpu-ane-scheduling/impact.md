# 变更影响

[修订 4 与决策留存的衔接](衔接决策留存.md)

## 起点与范围

正式版本新增本地并行能力。玩家希望排长在思考时，成员遇到新情况也有机会及时重选，战场推进不能为额外推理让路。按用户要求独立于[实施四](../define-model-inference-scheduling/proposal.md)立项，已从概要进入完整设计讨论。原 I1 允许串行、R2 明定一个进程，单通道行为符合原承诺。协同属于新增能力。本次替换派发入口时另有一项沿用 S1 的时序修复，见 H5。两者均不改变行动、角色所知或世界时间规则。

依据为 main 的 `741c422` 与起草时工作树。读过[项目原则](../../../AGENTS.md)、[游戏前提](../../../HudaMarkdown.md)、[提案与交付规范](../../../游戏架构图谱-模块与规格对照.md#提案规范)、[项目交接](../../../项目交接.md#开发现场)、[模块进度及 X3 上下游](../../../模块概要设计/模块概要设计.md#x3-模型推理与算力调度)和[双向登记](../../../模块概要设计/跨模块交接.md#x3-模型推理与算力调度)。实施四已 Apply、尚未归档。其 [I1–I8](../define-model-inference-scheduling/specs/model-inference-scheduling/spec.md)、[R1–R2](../define-model-inference-scheduling/specs/model-resource-delivery/spec.md) 是本案的有效增量基线，尚未进入主规格。沿用 J01–J18 的业务归属。

## 现有依赖

| 用途与原承诺 | 首次使用方与实际位置 | 提供方、写入方与来源 | 现有成立条件与隐含依赖 | 改动可能影响的行为 |
| --- | --- | --- | --- | --- |
| H1 正式建局、原局保留与换局 | [Battle](../../../game/runtime/battle.gd) 从 [Product](../../../game/product.gd) 建局，[X3.begin/ready](../../../game/inference/entry.gd) 取得安装、申请占用 | 发行锁定文件，[G6](../../../game/resources/model_catalog.gd) 冻结唯一清单，X3 负责进程、实际分配与释放 | G6 目前只认一份完整清单。原局与候选只能共用同版只读权重。两模型是可玩局前提，历史跳过加载 | 将可选组件列为必需会挡住 GPU 单独开局。另开进程若各算一份余量会超订统一内存 |
| H2 本人快选与规划 | [work.submit/material/deliver/reply](../../../game/inference/work.gd) 和 [protocol](../../../game/inference/protocol.gd) 已提供。C4 生成办法、C3 提交和采用、C1 规划仍待各自接入 | 本人材料由 [B3](../../../game/memory/materials.gd) 核准，X3 经 [materials](../../../game/inference/materials.gd) 登记尝试与实送，后端按原序打分 | 受理字节数含请求及上下文，不能替代 [worker 的最终模板分词](../../../distribution/mlx/worker.py#L229)。选项按原序返回全部原始分数，最高分并列无唯一选择 | 直接搬用研究输入会遗漏正式材料。按字节路由可能错误拒绝长文。预处理、模型消费、本人采用不可混记。B3.scope 依 Q1 分用途给权，原第 3 版仅按有无条目的解释退出 |
| H3 同一批算力如何分给不同人 | [capacity.select/account](../../../game/inference/capacity.gd) 在 [timeline.caught_up](../../../game/inference/timeline.gd#L122) 被调用 | X3 持有期限、剩余段、近期个人与阵营占用、排队次序。B1 设备加工和 B3 本人整理仅用余量 | 模型类别、长度、行数、续段构成估时分组，快选每行 150 毫秒作为估计下界。分配器只选下一批，未区分设备 | 另建队列会绕开公平分配和撤回。双路若各自只挑短文，GPU 独占的长文及规划可能一直排不到 |
| H4 运行资格和引擎余量 | [X4 Session._advance](../../../game/runtime/session.gd#L185) 截取已入站回执，推进、结清后才调用 caught_up | X1 独占有效时间，X4 独占当前运行与可派发边界。X3 收到同一轮单调截点 | 回调代表已追平，未提供整帧空闲时间或 CPU 许可。研究实现的 [CPU 注意力](../../../experiments/bridge-s1/company-ane/native.mm#L163) 按头并行 | 可能与感知、弹道、寻路和结算争用 CPU。等空闲的后台线程无权自行启动新段 |
| H5 发送、回执与交付 | [entry.dispatch/receive](../../../game/inference/entry.gd#L176)、[local_process.send](../../../game/inference/local_process.gd#L156)、[worker.serve](../../../distribution/mlx/worker.py#L386) | X3 负责隔离、限额、真实占用、最早可用时刻和终因。X4 依票据交回，原方确认及另行采用 | 一份活动批次、一个发送与在途位置、同步推理循环。当前设备故障可停止整个本地执行。暂停时只收件 | 仅改 parallel 无法并行。双通道回执可能倒序，单路故障不应波及健康通道或旧局 |
| H6 保存、续玩与局后依据 | [X3 分片](../../../game/inference/checkpoint.gd#L131) 交 [X2 版本路径](../../../game/persistence/archive.gd#L214)，X4 重收原方证明 | X3/1 保存单批、未付时间、原结果、尝试与占用。B1/B3 分别核对处理和使用凭据 | 已有缺席 X3 的旧来源，单路 Q4 已设计逐边保留原缺席和 X3/1 来源。G6 续玩按原组合核准 | 直接把 prior 从 0 改为 1 会丢失已承认的来源。已完成的答复不得因换设备重新评分 |

**审阅补充的原路径。** H1d 的非致命状态不能从 Session.progress 退错，否则 Battle 会撤销候选。X3 直接只读交 G1/G2，X4 不感知设备。H2e、H2f 分别由 [materials.finish](../../../game/inference/materials.gd#L126) 走 B1 的 result、B3 的 used 和 result，finish_processing 仅用于关闭。H5 的 [timeline._send_failed](../../../game/inference/timeline.gd#L110) 会在本轮结清后直接交答，偏离实施四 S1。按原负责方修复为受理后的无回包终因票，覆盖恢复、撤权和耗尽重试，任务 4.15。H6 的 [C2.restore_facts](../../../game/people/entry.gd#L460) 在原证通过后可推进同微秒世界序。若只换分支，再存可能触发 [wrong_inference_point](../../../game/inference/checkpoint.gd#L289)。由 X3 按当前合法点重封发布外壳，任务 5.13。

## 保留、删除与补齐

| 原有行为或缺口 | 必须保持的后果 | 退出的实现、规格与接线 | 新承接方和必要前置 | 不应受影响的模块 |
| --- | --- | --- | --- | --- |
| H1、H4 只有单进程预算 | 两套必需模型常驻，共存峰值受限，失败保留原局 | 新组合退出单进程独自认领全部额度的假设。R2 保留为原版本事实 | 发行和 G6 提供版本化能力，X3 对全部本地执行统一记账，CPU 不足禁用增量能力 | X1、E2、角色授权 |
| H2、H3 仅能为一种设备估时并派一批 | 输入完整、前台优先、个人与阵营公平、规划可续 | 重写单设备选批与估时，去掉按单一模型类别全局交替的假设。I2、I3 和原评分解析保留 | X3 复用一个工作登记及材料复核入口，按完整分词和设备能力分配 | B3 原件、C1/C3/C4 业务接口、B1 加工归属 |
| H5、H6 单批状态遍及发送、撤回、超时和恢复 | 每次消费有据，已撤回不能复活，迟回不倒填，同一工作只交一次 | 退出单批全局忙闲、全局设备故障与单活动批次存取假设，替换相应 I4–I8 单路约定及专用接线 | X3 逐通道持有物理状态，统一收件、核责、交付。X2 只处理声明的来源版本路径 | X4 同点次序、X1 暂停、D1/D2 授权与执行 |

实施时按上述职责共同替换。旧档只保留必要的原版解释与证明，禁止保留另一套旧调度器。研究目录不进入产品构建、安装、加载或运行依赖。

## 并行分工与写前判断

- **现行主规格。** 遵守 [X1 模型等待和时钟隔离](../../specs/simulation-clock/spec.md)、[T7、T12](../../specs/simulation-event-scheduling/spec.md)、[X4 阶段](../../specs/battle-runtime/spec.md)、[装配与用途](../../specs/runtime-assembly/spec.md)、[X2 共同点](../../specs/checkpoint-coordination/spec.md)、[B1](../../specs/battle-message-delivery/spec.md)与[B3](../../specs/personal-memory/spec.md)。实施四 [S1](../define-model-inference-scheduling/specs/simulation-event-scheduling/spec.md)、[A1/A2](../define-model-inference-scheduling/specs/runtime-assembly/spec.md)、[K1](../define-model-inference-scheduling/specs/checkpoint-coordination/spec.md)继续约束本案。
- **实施四先行。** 本案仅认领 H1–H6 的新增差异。原变更负责既有 GPU 组合和在途归档，不改其文档、任务与审阅记录。详细设计前按实际归档位置重读 I、R、K 与 J 系列。后继增量以实施四和决策留存发布的完整条款为前序，避免后归档的旧文字覆盖本案。
- **并行工作。** [C2/D1/D5 联合变更](../archive/2026-12-25-define-command-responsibility-and-succession/impact.md)正在处理任职、授权和收令。工作树已有产品清单、X2 archive、X4 session、G6、B1/B3、人员、行动、世界与项目索引的未提交编辑。原方保留任职变更及其版本路径。本案不改其进度。[U12](../archive/2026-12-25-define-command-responsibility-and-succession/detailed-design.md#u12-实际迁移顺序) 负责 X2 整组逐步迁移。多来源选择和缺席证据传递归单路 K1。本案按 K2 只接 2 → 3。禁止覆盖另一会话清单。
- **尚无结论。** [独立研究](../../../experiments/bridge-s1/company-ane/README.md)只有短输入和独立推理记录。完整角色输入分布、引擎与 Gemma 同跑的余量、不同精度的玩法影响均未知。[持续训练](../establish-system1-continuous-training/proposal.md)仅承接以后获准的局后使用，本案不扩大采集权。
