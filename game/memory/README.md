# B3 个人记忆与核对

B3 以出勤人为单位保存角色真正接触过的材料。B2 决定当时辨认到什么。B1、C2 保管原件。B3 维护个人印象、回忆、核对过程和实际使用的版本。选择、命令生效、是否汇报及压力后果留给相应使用方。

[接入记录](../../openspec/specs/personal-memory/接入记录.md) · [上下游约定](../../模块概要设计/跨模块交接.md#个人记忆与核对) · [正式入口](../runtime/installation.gd) · [运行服务](service.gd) · [B2 个人感知](../perception/README.md)

## 装配与内容

[E1](../runtime/installation.gd) 在装配期注册各角色的批准函数。工厂声明消费 `B3`，使用 `resources.B3.call(proof,1)`。内置模块通过 `install_memory(role,approve)` 和 `memory_input(role)` 取得等价签发器。返回空值表示无权或版本不合。业务端用 `port.request(op,args)`，不取得服务或 E2 读取权。

[批准函数](../runtime/memory_access.gd) 由受信模块执行，输出 `observer`，按需限制 `term/post/purpose/work/generation/until/uses/permissions/package`。用途、工作、代次、岗位须同源。C4、X3、D2 只能取得批准的那一个材料包。B4 要求在任指挥岗位。C1/C3 共享个人经历，工作和回执分开。相同范围再次签发令旧端失效。时间均为本局有效微秒，`until` 为首个不可用时点。变更请求带非空 `id`，代次来自审批，同键异参返回 `conflict`。角色退场禁止再次取得本人端。

| 所有者 | 内容和时机 | 约束 |
| --- | --- | --- |
| [G6](../resources/memory_catalog.gd) | `modules.G6.memory` 提供 `version=1`、`revision`、`profiles`，可选 `lexicon` 将已读词组映射到 `facet` | 按人配置 `reserve/slots/recover`、`protect/fresh/interference/boost`、`recall/rehearse/focus/organize`、`page/budget/lifetime`。槽位和精力按份，预算按字符，页按条，其余按有效微秒。`retention` 分别给 `text/place/time/subject/method/negative/condition/source/space` 的期限，不能短于保护期。`labels` 可给感官与内容称谓 |
| [C2](../people/personal_files.gd) | `modules.C2.memory` 按稳定身份给档案键。沿用 `appointments` 的任期、设备、权限、通道及岗位，`command_posts` 声明指挥岗位 | 仅在有出勤者时要求对应档案。岗位变更不转移个人印象。`records` 每件有 `id/version/kind/channel/until` 和 `person` 或 `post`，可有 `label/quote`。`briefing/dossier/handover` 给 `parts`，可按段号给 `maps`。`message` 只指向 B1 通道，不带正文 |
| C2 空间材料 | `maps` 每段只给该段明确表述的 `{kind,value}` 数组。`anchor/connection/area` 沿用 [E4 的节点、边及凸区域](../traversal/README.md#个人空间) | 个人称谓下的标识，不放世界编号。同一参照且明确相连才可合用。仅辨认成功的段落进入空间材料，未知或猜测不补全路线 |
| [D1](../action/personal_authority.gd)、[D2](../action/resource_use.gd)、[E3](../action/reading_work.gd)、[E5](../equipment/endpoint.gd) | 档案用 `read`，笔记用 `notes`。沿用 [通信通道](../communication/README.md) 的 `display/store` 和相应设备功能、显示刺激、耗时、资源与消耗 | `store` 功能的 `note_bytes` 限制整件笔记容量。实物只存写入凭据和字节数，正文由本人保管。换手、功能失效、耗材不足会阻断相应操作 |
| [C5](../people/felt_response.gd) | 生效限制可附 `felt.text` 和可选 `link/until/eased` | 只交本人可感觉的变化或解除。身体失能由现有感官条件交付，不读取伤亡模块内部诊断 |
| C2、D4 | `campaign` 与 `continuity[稳定身份]={battle,key}` | 仅引用同战役、同人且经批准的结算材料。没有许可不带入前史，绝不沿用上一场岗位和原件权限 |

## 业务操作 v1

| 操作 | 调用和结果 |
| --- | --- |
| P1、P14 取材 | `material/context` 可带 `question/refs/budget/until`，`expand` 必须指定本人引用。返回 `package/version/at/until`、短文 `text`、结构化 `items`、`complete/more`。超预算时保留整组限定或返回 `narrow_scope`。`recheck(package)` 给 `current/changed/expired/unavailable` 与可公开的变化范围。C4、X3 取同版 `context`，重新取材归本人 |
| P2、P11 主动投入 | `recall` 带 `refs` 或 `cue`，`maintain` 带 `refs` 与 `mode=focus/rehearse/organize`。`effort` 按段投入，`until` 限期。返回 `operation`、已投入量、进度和已完成引用。`progress(operation)` 只查询。`cancel(operation,pause=true)` 暂停当前投入，原操作附 `operation` 继续。`release(refs)` 仅释放关注。竞争时返回 `busy/capacity/occupied` |
| P2、P12 查证 | `read(mode=inspect/channel)` 查 B1 收件，`mode=directory` 查 C2。`mode=open` 传 `reference/version` 或 `bookmark`，可带 `parts/reread`。B1 中断后 `mode=resume` 带操作号。C2 重新打开时跳过已读部分。`finished` 仅说明操作结束，`results` 随实际辨认继续交付。取消保留已取得的内容 |
| P12 私注 | `note(channel,parts,refs)` 写个人表述，修订另带旧 `note/version`，产生新版本。`bookmark(reference,version,reason)` 不复制原文。`excerpt(reference,version,part,channel)` 先由保管方发摘录许可。操作进度给 `note/version`。`reopen(note,version)` 从实际载体重读，按辨认结果形成新印象 |
| P3、P6、P8 | `interpret(package,refs,text,stance)` 给 `accept/doubt/reject/hypothesis/clarify` 之一，可带 `confidence/disputes` 或有来源的 `connection` 假设。已处理的原令依据交 D1 `handled`。确已理解的 `meaning=support/pressure` 可带 `context/relation`，按来源一次交 C5 `understood`。D1 以 `feedback(order,version,kind,reason)` 交本人可知结果。C2 的 `publish(document)` 与 `withdraw(document,version)` 管资料 |
| P4、P5、P7 | `space(package)` 交 `material`，C4 提供个人起终点、队形与方法调用 E4。`briefing` 只在当前指挥者范围取材，设备共享另走 B1 T8。`basis` 仅给 D2 是否适用，不给新事实 |
| P9、P14 | 本人具 `organize` 许可才可 `organize(package)`。无调度返回同版原材料。X3 按同一包领取 `organize`，需外送时双方均须有 `external` 权限。返回 `operation/claim`。`used(package,refs,outcome=input,claim)` 登记实际输入并返回 `receipt`。`result(operation,claim,receipt,order)` 只采用该包全量依据的重新编排，无法保留限定则退回原文。本人再次 `organize` 带操作号取结果，或 `cancel`。其他使用者按实际采用登记 `used`，不得用预取代替 |
| P13 任务关联 | `attach(refs,question,seen,phase,until)` 关联受信工作的本人依据，阶段 `active/paused`。`changes` 只含关联引用及变化，`detach` 结束当前工作，不能取消任务义务。C4 对本次包用 `changes` 复核 |
| P10 结算 | D4 的 `settle(decision,refs)` 限于显式批准的个人条目。E1 终局封存，`Battle.memory_history()` 仅在结束或只读历史阶段开放。回到对局需由 E1 重新签发，旧端口无法使用 |

`handled / understood / changes` 用 `progress(use,work)` 取得游标，`take(use,cursor,through,limit,work)` 领取连续页，保存本方采用记录后 `confirm(use,cursor,next,work)`。重复确认返回原进度。旧凭据、失效页及未来时刻不能推进。动作的 `request("progress",...)` 与领取游标的 `port.progress(...)` 分开。

## 时间和存取

[输入](sources.gd) 按 B2 本人页及 B1 各用途分别领取，记录实际采用后确认。提示只凭当次察觉的接触引用申请。[经历](experience.gd) 保留客观到达、本人接触、主观认识和提取轨迹。[投入](activities.gd) 逐段计费。[材料](materials.gd) 与[工作](work.gd) 只使用允许提取的内容。未进预算不会加速遗忘，回忆不能恢复引用权。

[X2](../runtime/memory_checkpoint.gd) 在候选局核对共同截面、上下游游标、授权与在途操作。[E1](../runtime/session.gd) 保存 `personal-memory/1` 与原方进度，暂停不推进有效时间。缺失历史时仅允许可证明从未有个人观察、通信与认知工作的空历史迁入。其余拒绝切换，原局和原档保留。
