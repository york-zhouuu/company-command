# 独立审阅与决定

**单路 Apply 已完成，独立设计、分组和整体交付静态审阅通过。** 以 [任务及逐项依据](tasks.md) 和 [跨模块交接](../../../模块概要设计/跨模块交接.md#决策留存与同局恢复) 为准。没有启动游戏、模型或测试。未审任职案的独立发行，未实施角色采用、双路或训练。

## 审阅范围与结论

| 阶段及组号 | 设计修订、代码基线与未提交范围 | 独立审阅者与来源 | 已读范围及未覆盖项 | 结论与阻塞编号 |
| --- | --- | --- | --- | --- |
| 设计 | 修订 1，741c422 及未提交 U12 产品、存取、B3 和资格链，本案与双路修订 4、Q1–Q6 | continuity_design、continuity_migration，独立只读 | 两案增量与附件、B3/X3 交付和 X2/X4 原点及 U12 原版路径，未覆盖代码实现 | 阻塞 CD1–4，Q4-A/B 与 CD2/3 同根 |
| 设计复阅 | 修订 2，基线同上 | continuity_design | CD1–4 与传播至 H2、H5c、H6、任务和 Q1–6，未覆盖实装 | 设计通过 |
| 设计复阅 | 修订 2，基线同上 | continuity_migration | Q4-A/B，D5、K04 和双路修订 4 的前序及任务，未覆盖实装或 U12 最终发行 | 设计通过，按用户授权进入实施 |
| 重要组 1 | 设计修订 2，实装 A，741c422 加 U12 及下列单路改动 | continuity_design、continuity_migration，独立只读 | Q1–6、MLX 入站、原版转换、U12 换局，未含角色实用与协同运行 | CD1、Q4-A、I8、K04 需复阅 |
| 分组复阅 | 实装 B，基线同 A | continuity_design、continuity_migration | 同键重投、续轮、替换，B3 冻结原包、实送登记和原批位置 | CD1、Q4-A、K04 通过。I8 仍缺物理行反查工作状态和原派发时刻，重开 1.11、1.20 |
| 分组复阅 | 实装 C，基线同 A，增量见下 | continuity_design、continuity_migration | I8 以原行反查工作和派发时间，含重绑和迟回影响 | 双方定向复阅通过，组 1 已无已知阻塞 |
| 整体交付 | 实装 C，基线同 A，含交接与任务 | continuity_delivery | 由玩家继续、个人所知与实际执行倒查 | I8/K04 重开 1.11、1.20，其余范围未发现阻塞 |
| 组 1 定向复阅 | 实装 D，基线同 C | continuity_migration | I8/K04，核当前段、同次前段、空包和旧档路径 | 通过，未发现剩余组内阻塞 |
| 整体交付复阅 | 实装 D，741c422 加现场 U12 与 A 至 D | continuity_delivery，独立只读 | 沿用实装 C 所审修订 2、主规格及附件、Q1–6、GPU 与 ANE 修订 4 对接、进度与任务、撤回替换、暂停再存、切换、领取确认、终局及历史。复阅 I8/K04 的计数、票据、整段覆盖和旧版路径 | 通过，1.11、1.20 结清，整体静态审阅无剩余实质阻塞 |

## 发现及处置

| 编号、类别与来源 | 条款和实际路径 | 触发条件、后果与证据 | 负责方、阻塞范围 | 决定、交付与复阅 |
| --- | --- | --- | --- | --- |
| D5、K04 原协同案边界 | J08、I7、I8，原 scope 和 keep_progress | 有条目一律不留，前台丢原答 | B3、X3、X2，组 1 | 确认按 Q1–Q4 重分用途。旧条件限原版，修订 4 只承接后继 |
| CD1 源文外泄风险 | M9、I2、I7 | 规划可自由回显、错误正文或调用方自有参数带入原文 | B3、X3，1.1–6 | 修订 2 分开 text_result、最小记录和明细，申请前核准 |
| CD2、Q4-A 缺包误判 | M9、I8 | B3 实送登记晚于排队，候选原点无法判缺包 | B3、X3，1.11、1.18–19 | 修订 2 新增限定核对，无新增历史副本 |
| CD3、Q4-B 旧许可 | I8、K1 | queued、已发未回、入站、已领未确认可能被整体等值排除 | X3，1.12、1.20 | 修订 2 逐状态转换，旧确认不伪造新凭据 |
| CD4 交接终止 | I2、I6 | 已领未确认时失效可能覆盖原交付，早到申请可能被重绑覆盖 | X3，1.7–9、1.16 | 修订 2 保留终因和原交付，重绑后开放 |
| CD1 组审，实装 A 引入，已确认 | I2、1.2–4，work._submit、_parent、_permitted | 仅明细许可变化即可让同键重取原编号时被拒，续轮和替换也误用整份许可比较 | X3，组 1 | 实装 B 共用 _same_scope，必要批准一致才允许收窄明细，不能扩大原授权 |
| CD2、Q4-A 组审，实装 A 条件性遗漏 | M9、I8、1.18–19，checkpoint._corresponds → processing.matches_original | 原包形成晚于受理早于保存，单比保存点无法发现 | B3、X3，组 1 | 实装 B 原方核状态、工作、形成 ≤ 受理 ≤ 保存，空包同核 |
| I8、Q4-B 组审，原版遗留并影响本版，条件性遗漏 | 1.11、1.20，checkpoint._tickets、_corresponds → _rebind | 已发未回却带答会重算，入站缺回包切换后才报错，待付行号遗漏 | X3，组 1 | 实装 B 按位置核事件有无、原批、模型、计时、行和受限结果。矛盾在切换前退回。实装 C 补工作反查，核原派发时刻与计费行，保留已结待回收与超时迟回 |
| I8、K04 组审，原版遗留并影响本版，条件性遗漏 | 1.11、1.20，continuity.valid_input、checkpoint._corresponds → materials.record | 有回包却与 B3 本尝试登记脱节，晚至交付才把原答变为回执冲突 | X3，组 1 | 实装 B 逐登记核本人、包和版本，实发须有当前尝试输入。未实发失败无虚构实送 |
| I8、K04 整体审阅，原路径遗留、影响本版的条件性遗漏 | 1.11、1.20，checkpoint._corresponds 与 _tickets → timeline._finish、materials.record、used | 有完整原答却缺原输入覆盖或耗用与票不符，切换后才因缺据丢答 | X3，组 1 | 实装 D 共享 materials.covered_refs，在 continuity.payable 按同一尝试的既往分段与原行核输入完成、覆盖及计数。缺据退候选，无预付和伪造回执。普通失败、迟回、无权原件与专用用途沿原处理 |

## 用户决定与交接

用户确认概要三方向，要求独立审阅，若没有阻塞直接 Apply。本次仅实施单路存取与权限。协同案仅调整依赖，持续训练、角色接入各自承接。无提交、推送和归档授权。

### 实装 A 至 D · 分组与回退

未提交。以原 HEAD 741c422 和现场 U12 为基线。整组保留本案与协同案文档、Q1–Q6 和项目进度增量。只回退下列职责，不回退 U12 其他人的工作。原档和有效新档保留，不让旧读者改写新格式。

- CD1、D5　memory/materials.dependencies 和 processing.scope 改为同一次遍历给限制，替换空包判许可。inference/work、materials、timeline、entry 交 v2 许可和受限明细。无训练、外送和玩家读权增加。
- CD2　仅在 memory/entry 的 give、decision_basis 增量接冻结态，processing.matches_original 比对原件，inference/checkpoint._corresponds 接收。未送工作缺证直接退候选，无第二份原材料库。
- CD3、K04　product 只加 BEFORE_DECISION_RESTORE 和前序列表末边。persistence/archive 仅改 _upgrade_stage 保留 absent。inference/entry、checkpoint 及新增 continuity.gd 管 X3/2 原证、旧版、单路进度及受限交付。取消原 keep 混用，保留无权缺口。
- CD4　inference/work.reply 和 _has_handoff 核接手，close_job 保留旧交付和终因。entry.accepting、checkpoint.resume 在工作重绑后开放。无角色选项生成、实际采用及执行变更。
- game/inference、game/memory 两份 README，模块进度、图谱对照和项目交接只记录本案。两份 HTML 用图谱生成器读取同一份概要，仅更新 B3、X2、X3 进度与相关交付说明。X2 战役存档原链接改普通正文，避免被生成器识别为额外模块字段。实现均在当前未提交树，非回退提交。
- 实装 B、C 的回退范围还含 work 的授权比较、continuity 的输入关联、checkpoint 的原时、计费、批次与工作核对、processing 的受理原时和对应说明。均在组 1 一起交付，未增存档副本。缺证由 X3 退 inference_owner_mismatch 或 inference_ticket_mismatch，经 X4 及 X2 拒保存或切换，保留原件。
- 实装 D 同组改动只含 [原输入范围解析](../../../game/inference/materials.gd#L96)、[分段核对](../../../game/inference/continuity.gd#L93) 和 [消费票及入站行](../../../game/inference/checkpoint.gd#L224)，以及 Q4 说明与任务处置。原实时反馈仍走 materials.record 和 used。没有新增存档字段、原方或签发时机。
- 本组保留一套 X3 工作账和一份 B3 原包。去掉按空包判授权、以明细代续办、无接手清原答。新增 B3 针对同点返回是否相符、申请方核摘要接手和 X3/2 原方转换，分别为未发工作、清除原答和旧档服务。已有投影、X4 授权和 X2 迁移循环不另立维护方。
