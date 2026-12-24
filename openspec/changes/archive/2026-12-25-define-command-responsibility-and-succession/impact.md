# 变更影响 · 正式版组织、授权与履责

## 起点与范围

基线 741c422，起笔时 main 与 origin/main 同步，工作区干净。用户已确认 C2 写人和任期、D1 批准、D5 写责任的联合方向，要求本次完成设计与独立审阅。本文只提出变更。[分工及决定 R04、08、09、11、14、15、19](../../../../模块概要设计/模块概要设计.md)与[第四版连续性](../../../specs/unit-continuity/第四版接入.md)优先。正式版双方同规，不依赖模型已上线。以下是源码路径的静态判断，不推断实际对局表现。

## 现有依赖

位置均相对 [game](../../../../game)，按首次需要某结果的地方排列。I 编号供详细设计和任务引用。

| 用途与原承诺 | 实际消费入口 | 生产与写入 | 现有条件、缺口与影响 |
| --- | --- | --- | --- |
| I1 谁能出勤、增援何时在任 | people/entry.gd begin、deploy、mount、_arrival，health/entry.gd，equipment/entry.gd | E1 给定义，C2 unit.select → H4.admission → C2 unit.admit，E2 实体和身份，appointments.conflicts 校区间 | 初始与增援预定区间已校验。临时换人不能占去未来预约，未实际出勤不能记功。E5 仍取缺席名单 |
| I2 谁还能指挥 | visibility/entry.gd 获取 C2.player，communication/service.gd 依 roster，action/authority_entry.gd 依 term | people/appointments.gd active 看存活和截止，command_directory.gd holder 再看 B2.conscious，briefing 依公告 | 在册、临时不能发令、职位空缺及玩家知道分属不同事实。appoint 逐人更新全部岗位，直接对调会遇到旧人占位。history_at 和 held_at 只有时间难分同刻先后 |
| I3 谁能办理任命 | communication/service.gd request 的 appoint 分支与 permissions.gd，people/entry.gd roster、_appoint | B1 取得可回写 C2 的操作，旧路径仅核 owner、侧别与基础任期，通知可另发 | 入口存在不代表 A2 已能调用。不能作为正式审批。移除 B1 改任权，保留岗位原件登记、访问重绑及旧档归还 C2 的能力 |
| I4 玩家与下属发令 | command/orders_entry.gd publish_order、duty，visibility/entry.gd take D1.choices | action/command_authority.gd approves 要求玩家 seat，C2.briefing 也只认 seat。orders.publish 以人、任期、请求去重 | 正式下级和对手无独立发布通路，聊天与任务混在玩家入口。已发布记录不可充当下属知情。需保持 B4 的特殊阶段、未知保护及回执版本 |
| I5 收令适用 **修复** | communication/service.gd heard、adopt_piece → orders.receive → D1.applicable | 听全或阅读带 order 的片段就回调，receive 直接写 _duties，未要求独立处理依据。[B1-4 至 6](../../../specs/battle-message-delivery/spec.md)及 D5 概要要求区分 | 现有路径可绕开处理。更正为仅提供本人材料，按本人处理或既有明确授权复核。设备回音、整句辨认、读者进度仍由原方认定 |
| I6 责任何时允许行动 **修复** | action/authority_entry.gd reconcile → orders_entry.gd action_proof 对比 orders.gd action_scope、_holder | 运行检查现任、适用版和额度，历史查到首条相符事件即返回，未重建签署点前最后状态。receive 将收方归属按 named 判，而发方 post_owned 用于改令 | 已终止或已换任的旧依据可能被接受。显式分开发布权的继承、收件绑定、点名执行者。不得改变 CA1/2 已付代价 |
| I7 能否认定达成 **修复与扩展** | command/objectives.gd settle、assessment.gd assess、assessment_entry.gd reconcile | orders._valid 禁动态 condition，assessment_proof 只读初始任务，receive 写空条件，事件未统一带序。D3 按任务号和版本存区间，缺收件项和责任段 | 新版本、不同接收人和未决签收不可串用；旧结果按原目标继续可查。D3 管客观结论，D4 管公开和结清 |
| I8 查档与复职 | runtime/battle.gd consult 路径、persistence/records.gd 与 archive.gd 调 unit.published，people/personal_files.gd 经 B3/E3 查阅 | people/unit.gd seal、battle_files、published 依 D4 与任期，C2.files 管现存原件，B3 管自然记忆 | 当前历史名单不能代替带来源的专业、生涯、评价、协作与军功。跨场文件和局内授权分离。失踪真实结局不能通过检索或统计泄露 |
| I9 同点恢复 | runtime/assembly.gd 声明授权、participant.gd 恢复，visibility/entry.gd、communication/entry.gd、memory/entry.gd 处理旧片 | C2.appointments、C2.files、D1.command、D1.feedback、D5 等有历史拆分，D5 原存索引、limits 和结果 | 开局不能回调未就绪的 D5，恢复不得拿当前任期替代原任期。保留旧片归属迁移，移除无独立事实的副本 |

## 保留、删除与补齐

| 范围 | 删除及替换 | 保留和承接 | 不应改变 |
| --- | --- | --- | --- |
| I1–3 | 整体退出旧逐人任命、目录中共享的任职判断及 B1 任命反向接线 | C2 统一岗位区间、独立履职状态、公告及原件，D1 校资格。重建 roster 等受影响用途。保留 arrival、出勤、撤离、后方原证、身体绑定 | E2 世界写权、H4 生理时间、载具实收 |
| I4–6 | 删除旧 command_authority、orders、orders_entry 相应实现和专用接线、免处理写入、全局生效副本与首事件判断 | 按 P/A/T 条款重建。保留个人同意、撤回、消息传递、已付行动和合法发令记录。行动专属不变能力原样保留 | D2 争用、E3 执行、B2 感知、B3 私人认知、X3 调度 |
| I7–9 | 退出初始任务独占核对、旧档案投影及相应局部接线。按用途替换旧规格的冲突说明 | D3 分段判，D4 结清，C2 对外发布。X2 只协调。保留原始档及历史版本的受限读取 | 胜负算法、战役失踪概率与揭示时机、原场恢复边界 |

### 复审补充的实际接线

- I2/I6。action/consent.gd 以本人 term 和裸技能核准，people/entry.gd cooperation 以任职下标核原签，equipment/endpoint.gd、communication/network.gd 和 sharing.gd 在恢复时按单一时刻核旧任期。U4、U12 改为岗位、技能与当时批序。authority_entry.gd:119、people/entry.gd:166、reservation_entry.gd:58 和 reservations.gd:206 对 E2.duties 的冗余声明一并退出。
- I3/I5。action/entry.gd:53、reading_work.gd 的 E3.media 仅被申请才有私有片。memory/work.gd:121 现仅对 B1 订单交 handled。communication/permissions.gd、sharing.gd:156 限定 D5 的 progress。U2、6、7 分别承接查档、处理凭据和正式进展，禁止借 B4 供给或绕过真实发送。
- I7/I9。assessment.gd:2、51、88 直接引用 Orders.qualifications，改由 D5 按段交证。原 objectives.gd 固定目标不能被动态令替换。runtime/session.gd:79、agenda.gd:67、persistence/archive.gd:215、runtime/battle.gd:223 对应候选顺序、单后继、单步转换和查档权。U12 增加有声明的分阶段转换和筹备版本用途，保留既有任期权属、同点语义及多分支。

## 并行分工与写前判断

- 本提案是三方共同职责的新变更。旧 [履历产品稿](../../build-personnel-dossiers/proposal.md) 无实施清单，其十项产品承诺由 P 条款逐项承接，旧稿保留历史与阅读价值，不再另建档案实现。旧角色和指挥框架不作授权来源。现行 UC1/2、CA1/2、B1、EX 条款继续有效，详见[规格依据](specs/依据.md)。
- [B4 在途约定](../../define-player-visibility/specs/player-visibility/spec.md) U2、U5、U14、[持续行动](../../fix-joint-action-authority/design.md)、[恢复](../../fix-subscription-recovery/design.md)、[装配](../../fix-battle-assembly/design.md)、[发布边界](../../fix-unsettled-publication/design.md)、[X3](../../define-model-inference-scheduling/design.md) 保留各自交付。共同涉及入口和历史片，当前仅登记依赖，不移动这些变更。若先归档按最新条款重读。若本案先落地，同步原方接入说明，禁止再次接回旧入口。
- 本会话负责 C2/D1/D5 与必要的原方接入，先让原方交出 U 表能力，后接具体使用方。Apply 前及切换前查实际工作区、相同条款和版本，发生重叠先统一写入者。仅模型和界面实际使用留各自后续提案。未见其他未提交写入，不推断其他会话已停。
