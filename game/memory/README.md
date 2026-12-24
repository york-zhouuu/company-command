# B3 个人记忆与核对

B3 以出勤人为单位保存角色真正接触过的材料。B2 决定当时辨认到什么。B1、C2 保管原件。B3 维护个人印象、回忆、核对过程和实际使用的版本。选择、命令生效、是否汇报及压力后果留给相应使用方。

[接入记录](../../openspec/specs/personal-memory/接入记录.md) · [上下游约定](../../模块概要设计/跨模块交接.md#个人记忆与核对) · [正式入口](../runtime/assembly.gd) · [运行服务](service.gd) · [B2 个人感知](../perception/README.md)

## 装配与内容

[B3 入口](entry.gd) 向批准的使用方交付 `B3.memory` v1。装配清单版本为 2，旧清单 1 与 X3 的前序缺席按[同点核对](../inference/README.md#保存与恢复)办理。消费方声明本用途及批准函数，调用 `take("B3.memory").call(proof,1)`。签发失败不取得端口。后续用 `port.request(op,args)`，不能获得服务或 E2 读取权。

[批准函数](../memory/permissions.gd) 由受信模块执行，输出本次运行的 `run` 和本人 `observer`，按需限制 `term/post/purpose/work/generation/until/uses/permissions/package`。用途、工作、代次、岗位须同源。C1、C3 可创建本人材料包。C4、X3、D2 只能按批准的包和各自用途操作，C4 无创建权。B4 独立经 [P5 v2](briefing.gd)按在任指挥岗位取持续简报，不签发个人工作包。C1/C3 共享个人经历，工作和回执分开。相同范围再次签发令旧端失效。时间均为本局有效微秒，`until` 为首个不可用时点。变更请求带非空 `id`，代次来自审批，同键异参返回 `conflict`。角色退场禁止再次取得本人端。

| 所有者 | 内容和时机 | 约束 |
| --- | --- | --- |
| [G6](../resources/memory_catalog.gd) | `modules.G6.memory` 提供 `version=1`、`revision`、`profiles`，可选 `lexicon` 将已读词组映射到 `facet` | 按人配置 `reserve/slots/recover`、`protect/fresh/interference/boost`、`recall/rehearse/focus/organize`、`page/budget/lifetime`。槽位和精力按份，预算按字符，页按条，其余按有效微秒。`retention` 分别给 `text/place/time/subject/method/negative/condition/source/space` 的期限，不能短于保护期。`labels` 可给感官与内容称谓 |
| [C2](../people/personal_files.gd) | `modules.C2.memory` 按稳定身份给档案键。沿用 `appointments` 的任期、设备、权限、通道及岗位，`command_posts` 声明指挥岗位 | 仅在有出勤者时要求对应档案。岗位变更不转移个人印象。`records` 每件有 `id/version/kind/channel/until` 和 `person` 或 `post`，可有 `label/quote`。`briefing/dossier/handover` 给 `parts`，可按段号给 `maps`。`message` 只指向 B1 通道，不带正文 |
| C2 空间材料 | `maps` 每段只给该段明确表述的 `{kind,value}` 数组。`anchor/connection/area` 沿用 [E4 的节点、边及凸区域](../traversal/README.md#个人空间) | 个人称谓下的标识，不放世界编号。同一参照且明确相连才可合用。仅辨认成功的段落进入空间材料，未知或猜测不补全路线 |
| [D1](../action/personal_authority.gd)、[D2](../action/resource_use.gd)、[E3](../action/reading_work.gd)、[E5](../equipment/endpoint.gd) | 档案用 `read`，笔记用 `notes`。沿用 [通信通道](../communication/README.md) 的 `display/store` 和相应设备功能、显示刺激、耗时、资源与消耗 | `store` 功能的 `note_bytes` 限制整件笔记容量。实物只存写入凭据和字节数，正文由本人保管。换手、功能失效、耗材不足会阻断相应操作 |
| [C5](../people/felt_response.gd) | 生效限制可附 `felt.text` 和可选 `link/until/eased` | 只交本人可感觉的变化或解除。身体失能由现有感官条件交付，不读取伤亡模块内部诊断 |
| C2、D4 | [S7 本人经历](../../openspec/changes/archive/2026-12-24-define-campaign-saves-and-branches/detailed-design.md#个人经历) | 由 C2 取得所选来源的本人记录。D4 只给人员资格，关卡不再指定票据。第四版已接本人离场截止及出勤资格 |

## 业务操作 v1

| 操作 | 调用和结果 |
| --- | --- |
| P1、P14 取材 | `material/context` 可带 `question/refs/budget/until`，`expand` 必须指定本人引用。返回 `package/version/at/until`、短文 `text`、结构化 `items`、`complete/more`。超预算时保留整组限定或返回 `narrow_scope`。`recheck(package)` 给 `current/changed/expired/unavailable` 与可公开的变化范围。C4、X3 取同版 `context`，重新取材归本人 |
| P2、P11 主动投入 | `recall` 带 `refs` 或 `cue`，`maintain` 带 `refs` 与 `mode=focus/rehearse/organize`。按线索回忆时，首个目标投入完成后才给命中或未想起。保留仍记得的原事发、收读与过时时刻。撤权后可以按仍记得的来源或类别找回阅读印象，不能还原受限原文。`effort` 按段投入，`until` 限期。返回 `operation`、已投入量、进度和已完成引用。`progress(operation)` 只查询。`cancel(operation,pause=true)` 暂停当前投入，原操作附 `operation` 继续。`release(refs)` 仅释放关注。竞争时返回 `busy/capacity/occupied` |
| P2、P12 查证 | `read(mode=inspect/channel)` 查 B1 收件，`mode=directory` 查 C2。`mode=open` 传 `reference/version` 或 `bookmark`，可带 `parts/reread`。B1 中断后 `mode=resume` 带操作号。C2 重新打开时跳过已读部分。`finished` 仅说明操作结束，`results` 随实际辨认继续交付。取消保留已取得的内容 |
| P12 私注 | `note(channel,parts,refs)` 写个人表述，修订另带旧 `note/version`，产生新版本。`bookmark(reference,version,reason)` 不复制原文。`excerpt(reference,version,part,channel)` 先由保管方发摘录许可。操作进度给 `note/version`。`reopen(note,version)` 从实际载体重读，按辨认结果形成新印象 |
| P3、P6、P8 | `interpret(package,refs,text,stance)` 给 `accept/doubt/reject/hypothesis/clarify` 之一，可带 `confidence/disputes` 或有来源的 `connection` 假设。已处理的原令依据交 D1 `handled`。确已理解的 `meaning=support/pressure` 可带 `context/relation`，按来源一次交 C5 `understood`。D1 以 `feedback(order,version,kind,reason)` 交本人可知结果。C2 的 `publish(document)` 与 `withdraw(document,version)` 管资料 |
| P4、P5、P7 | `space(package)` 交 `material`，C4 提供个人起终点、队形与方法调用 E4。P5 按任期被动提供允许的印象、限定及异议，不触发回忆，设备共享另走 B1 T8。`basis` 仅给 D2 是否适用，不给新事实 |
| P9、P14 | 本人获准后调 organize(package)，把申请号交 [X3.organize](../inference/README.md#限定的本地加工)。X3 经 material_scope 与 organize 取得当前范围与领取号，按 register_input 登记原尝试，由 B3.input_evidence 核实送段。used 按本次尝试与原引用核完整回执。result 只接原引用全排列。不能采用时用原件或按原权关闭。claim_state 只续本次恢复仍有效的领取。C1、C3 发起待接。 |
| P13 任务关联 | `attach(refs,question,seen,phase,until)` 关联受信工作的本人依据，阶段 `active/paused`。`changes` 只含关联引用及变化，`detach` 结束当前工作，不能取消任务义务。C4 对本次包用 `changes` 复核 |
| P10 结算 | B3 只在结清时经 `B3.continuity` 向 C2 交本人的自然记忆。C2 独占存档登记，未出勤增援只保留待用依据，实到时按原进度续接。换岗不重领。 | 仅终局或获准回看可用 `Battle.memory_history()`，只含本局形成或实际采用的材料，不导出前史原行、内部变化簿、档案票据、旧岗位授权或跨场任务。旧档缺必需依据退候选 |

`handled / understood / changes` 用 `progress(use,work)` 取得游标，`take(use,cursor,through,limit,work)` 领取连续页，保存本方采用记录后 `confirm(use,cursor,next,work)`。重复确认返回原进度。旧凭据、失效页及未来时刻不能推进。动作的 `request("progress",...)` 与领取游标的 `port.progress(...)` 分开。

## 时间和存取

[输入](sources.gd) 按 B2 本人页及 B1 各用途分别领取，记录实际采用后确认。提示只凭当次察觉的接触引用申请。[经历](experience.gd) 保留客观到达、本人接触、主观认识和提取轨迹。[投入](activities.gd) 逐段计费。[材料](materials.gd) 与[工作](work.gd) 只使用允许提取的内容。未进预算不会加速遗忘，回忆不能恢复引用权。

[X2](../memory/checkpoint.gd) 在候选局核对共同截面、上下游游标、授权与在途操作。[X4](../runtime/session.gd) 保存 `personal-memory/2` 与原方进度，暂停不推进有效时间。缺失历史时仅允许可证明从未有个人观察、通信与认知工作的空历史迁入。其余拒绝切换，原局和原档保留。

## U1 出发简报

内容方提供 D4.extraction.zones（本方名称至 AABB），其他参战阵营按 other_zones[阵营] 提供同形定义。G6 拒绝缺少任一参战方、空区域或无效边界。E1.departure v1 只给 C2；C2.files 的 departure(actor,person) 只供 B3 建书及同局取证，返回首次入场时刻和本人出发前获发的名称、锚 ID、中心位置。名册不符拒绝建书，未入场无活跃用途。

B3 每点一条 departure 原印象，从首个在场时刻起计记忆时间，允许遗忘、回忆。换任和 S4 恢复不另发。存档必须保留同一原印象、回忆来源和材料包，旧 personal-memory/1 无简报原据时拒绝同局恢复。S7 过滤旧交接锚及关联边，保留可记住的经历。C2 地图连接可引用 JSON 紧凑数组字符串 ["departure",阵营,点名]，普通资料不能定义此锚或授予 exit_zone。没有资料说明怎么走时只有点，没有路线。

临时改令沿 D5 → B1。口述由 B2 仅交连续听清的完整句子；数字送达提示不含正文，B3 从实际查读的部分形成记忆，全部正文读毕才可能收到正式命令约束。转述须再发送。迟到、漏听与未读均不从当前命令补全，发令岗位记录也不写入收件人的简报。旧指示、后续消息可共存，不代替本人决定。

## U1 个人经历截止

B2 不再出勤时，B3 取 E2.memory_cut v1。仅活人确已交接才在本局私有书中保留 exit_receipt（at、seq、effect），局后记忆回看不输出这份私有依据。原时刻结清记忆变化并关闭材料、任务。S4 沿 E2 同点重认，死亡、错人、错时、失去依据均不能作为撤出者续接。技术性停读回执可迟到，不增加本人经历。

D4 在 continuity 资格内按稳定身份交 departures，C2 只在本局本支 settling 按人调用 B3.continuity v2(cut, actor, person, departure)。在场传空，已离场须与原件相同。B3 只交本人可延续的自然经历，C2 写入当前战役起点加 data.cut，封存后归队仍用原时刻。外层记录保持共同终局点。[实际离场](../world/README.md#u1-实际离场)以及 D4 的结论已由 U1 2.2、2.3、2.13 接通。H4 继续原伤不会延长 B3 个人经历。

### 同局决策记录

[正式交接 Q1–Q6](../../模块概要设计/跨模块交接.md#决策留存与同局恢复) · [X3 角色接口 v2](../inference/README.md#角色调用和回交-v2)

`memory.material_scope` 分开本地、同局、可逐字派生、明细和外送权限。快选只保留受约束的原映射与结果，规划还需 text_result。明细须经过全部来源及其依赖与申请方许可。X3 在共同点通过 `decision_basis` v1（原点、含受理微秒的本人工作身份、原范围、申请截止微秒）只取相符与否。此时核冻结包和原依据，正常运行另复核当前资格。沿用 B3=3 与 personal-memory/2。P9 排序、B1 设备原文及 S7 跨场经历各按原用途。
