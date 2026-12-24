# B1 沟通与送达

[变更与双方接入](../../openspec/specs/battle-message-delivery/接入记录.md) · [模块分工](../../模块概要设计/跨模块交接.md#发射与送达) · [装配](../runtime/assembly.gd)

B1 保存原话、谁实际发出了哪一段、它经什么渠道到达、接收人有权查阅什么、实际辨认出了什么。个人判断留在角色侧。连长没有收到回音时，不能查询对方的注意力、设备故障或后台投递进度。

**整句语音。** [U8](../visibility/README.md)由 G6 在提交后确定句界。`part` 是传递片段，B2 按实际发声、播放和注意交完整辨认结果。中断不影响已完成的发射，录音、转写和原话各有独立取得条件。

## 建局与使用范围

R2　B1 构建期先用 B2.register v1 关联阅读，完成命令接线后提供 B1.heard v1。[B2 自行接入](../perception/README.md#运行与写入权)，仅对实际辨认的整句交本人、原件号、片段号、发送尝试号、实际频道和辨认时点。B1 按本人、任期与尝试确认实收。B3 交本人材料给 D1，D5 只采纳经授权的处理结果。与玩家取得观察、本人理解及执行分别处理。

协议 `battle-message-delivery/1`，E2 世界来源版本为 3。B1 装配清单版本为 2，旧清单 1 的迁移按 [X3 同点核对](../inference/README.md#保存与恢复) 办理。`modules.B1.version` 如提供须为 1。时间使用 X1 有效微秒，`until` 是首个失效时刻。未配置通信的对局没有默认频段、设备、任职或共享。

| 提供者 | 内容与条件 |
| --- | --- |
| [G6](../resources/communication_catalog.gd) | `modules.G6.communication` 含 `version=1`、`revision` 和按通道名索引的 `channels`。每条声明 `mode`（`text / voice / courier / shout`）、`capacity / duration / ttl / retain / retry`。`delay / retries / priority` 控制延迟、重试和等待次序。`routes` 各行是有序中继人，空路线直达。`alternatives` 只列事先授权的同介质备用路径。`reverse` 单独选回程。 |
| [E2](../world/communication_view.gd) | `range` 为可达距离，交件必须有正的范围。`environment` 指定本局有效环境实体，取相交范围内 `environment.communication[band]` 的 `interference / delay_factor / capacity`。逐段与通道干扰容限、容量和有效位置合并。缺必要位置或环境时等待、重试或过期。 |
| [C2](../people/appointments.gd) | `modules.C2.appointments` 按出勤实体索引。`term` 递增，可给 `until`。`posts / groups / channels / contacts / rights / fields` 分列岗位、群组、通道、可联系目标、权限和采集范围。联系人写为 `person/编号`、`post/编号` 或 `group/编号`。`devices[通道]` 给 `item`，可带 `host / remote / label`。`alerts=false` 静音。 |
| [D1](../action/communication_authority.gd) | `send / receive / read / quote / forward / publish / share / relay / receipt / record / transcribe / summarize / store` 按用途授权。能转交封件不产生阅读权。原件的 `rights` 还要单独允许阅读、摘录、转交及来源披露。 |
| [E5](../equipment/endpoint.gd) | 介质的 `functions` 把 `sample / send / receive / relay / display / alert / store / record / play / transcribe / summarize` 映射到 `equipment[型号].functions`。操作由实物当前功能、宿主、库存、`duration / cost / resources` 和存储字节上限 `storage` 决定。无设备的喊话与当面递交按人推进。 |
| [E3](../action/media_operation.gd) 与 [D2](../action/resource_use.gd) | `resources[操作]` 给所占个人资源。设备按实物排他。`effects.speech / display / alert` 使用 `kind / intensity / radius`，可带 `data / private / skill`。语音须实际发声，文字须实际显示。`alert.header` 仅在本人辨认出可见提示时允许带目录信息。正文按可独立辨认、传输、打断的最小片段创作。 |
| E1 | `modules.E1.subscriptions` 每项含 `id / actor / channel / target / fields / period / stale / until`，可给 `since / label`。字段必须同时获通道、本人和本次订阅准许。位置按 `precision` 降精度。 |

## 签发与持久领取

[B1 入口](entry.gd) 提供 `B1.message`。消费方声明需要、批准函数及本人用途，用 `take("B1.message").call(proof,1)` 签发。批准函数从实际出勤依据给出当前 `run` 和 `observer`，按需限定 `term / uses / post / until / evidence`。[端口](permissions.gd) 每次复核任期与原范围，换局重签。

- `request(op, args)` 的写入请求带非空 `id`，可给整数 `generation`。授权修订另带 `revision`。同一人、任期、签发方、岗位和用途内，重复同一请求返回原结果，异文返回 `conflict`。已撤销的精确摘录不能凭重复提交再取。`accepted` 仅表示受理。
- `progress(use)` 取得本用途游标。`take(use, cursor, through, limit)` 领取截至指定时刻的连续页，各项含 `id / at / data`。先按项持久采用，再 `confirm(use, cursor, next)`。未确认重领同页，空页不推进。`outstanding_page` 要求覆盖待领整页。`invalid_cursor` 取返回的当前游标，`obsolete` 重新获准后重绑。撤权收回旧页，确认不会触发设备回执。
- [记录](records.gd)保存原件、递交尝试、已到副本和本人片段。[交付记录](journal.gd)分人、任期、使用方和用途保存技术进度。已领一页无法替另一用途签收。

## 任命和岗位命令

[D1、C2 与 D5](../command/README.md)分别核权、落任和记录责任。B1.formal 只向 D1 证明本人实收与原件。岗位保留单一原文，同版再收按实际收件人、任期、片段及发送尝试记载。B3 的解释、设备回执和主动签收分开。B1.appointment_path 交联络依据，任命重试仍须使用可认证媒介。B1.progressScope 交订阅变动，D5.progressValid 对未发进度字段逐一复核。

## 操作与反馈

| 调用方 | 操作和取用 |
| --- | --- |
| D1、C1/C3、D3、D5 | T1 `submit` 给 `kind / channel / target / version`，目标由 `kind / id` 构成。`parts` 为有序文字，`attachments` 每份带 `text / version`，可限 `audience / until`。`observed` 可未知。D5 的 `order / amend / cancel / progress` 交 `order / constraints`，D3 的 `assessment` 交结论依据。D1 接报告、求助、标记、持续公告、转达和回复。`retry` 给 `attempt`，从首段或 `from_part` 重新收费发送。`withdraw` 只停止未发部分。已发内容用新消息更正或撤销。 |
| D1、C1/C3 | 本人有限预授权归 D1.standing。B1 不判断是否接受命令，不按旧委托再造本人授权。个人 `mark` 受本人证据的标记、时间与精度限制。私人目击不会启动共享。 |
| 原提交方 | T2 `delivery` 仅供 D1/D3/D5 技术处理。`returned` 只接真实返回的结果。`receipts` 可准许 `received / opened / played / button`。按键、回复、更正用 `reference` 或本人 `previous` 关联。回程仍需占用通道。口述 `retell` 由转述人署名。 |
| B3 | T3 用 B2 本人的 `link` 请求 `notice`，再领同名用途。只听见提示声不能取得正文。T4 可直接 `inspect` 指定 `channel`，目录也要实际查阅。`open` 按 `reference / version` 和可选 `parts / reread / until` 申请阅读或播放。`stop / resume` 传 `operation`。中断后按剩余片段核权。 |
| B3 | T5 `portions` 交实际目录、空目录、辨认的片段、可见出处和缺口。`finished` 仅表示查阅操作结束，实际辨认可能晚到。内部 `family` 仅用于同源关联，禁止展示或外发。按 `link` 与 B2 本人经历关联。听清的词由 B2 交付。T6 `reference` 带 `reference / version / use`。`bookmark` 只留引用，`onsite / quote / forward` 须带已读 `part`。`withdrawals` 收回失效引用和许可。转交 `forward` 或节选 `excerpt` 用 `source_version` 和有序 `permits` 再核权。 |
| C2 | T7 把限期岗位原件引用登记到 C2。`rebind` 依签发岗位取现任有权接触的引用，`deposit` 可按登记号查询登记状态。目录查阅仍经 T4。一次群发固定发布名单，持续公告按当前资格开放。 |
| E1、E5、D5、B4 | T8 `subscribe` 给 `subscription` 定义，`revoke` 给订阅号。E2 仅按授权提供位置、楼层和身体概况。人数和独立读数由 [E5 P7](../equipment/README.md#独立观测和-b4)经 E5.samples v1 绑定。独立的 sample 操作只允许 D5 提供进度。提交 `subscription / field / value / at / version / precision`。不同来源并列，按各自采样时刻和版本判新旧。B4 通过 [T8 v2](sharing.gd)按接收任期取有效报告快照。B4 已通过 `contacts.shared` 采用，过时和撤权按当前资格处理。[U10](coverage.gd)另交有效联系和延迟。 |
| B3、X3 | T11 设备的 transcribe、summarize 仅按原设备、当时持有者和处理授权发出。B1.message 装配 v2，凭据 v1。[X3](../inference/README.md#限定的本地加工) 逐项确认 process 页，本地处理。result 须与本次实送、原片段和版本相符，含 request、generation_key、attempt、version、part、receipt、text，range 为 whole_received_unit，gaps 为空。失败或撤权关闭，显示与真实保存分别核令，派生件不能代原件回执。 |

## 时间、恢复与终局

**R1 · 设备读数。** [B1 构建共享](service.gd)后即申请 [E5.samples v1](../equipment/README.md#独立观测和-b4)，在恢复前接好。等待项不得附带取数凭据。在办项按原订阅和原动作逐字段核对，无法归属拒绝本次载入。已取走的即时读数只核来源和有效期。留存凭据在完工取数时须复核原端点及代次、当前连接和收方资格，断联时不取走缓存，也不要求再支付一次采集。过期、换代或淘汰的字段留空，全部缺失不发报告。已发出的按原件和原传播进度继续。位置、楼层和身体概况沿用 E2 来源。存档格式不变。

发射与接收使用相同的分段编号。声音携带内部原件、分段、尝试和实际频道，B2 仅在听清整句时交回。显示的辨认结果只对应当时那页。设备写入按[原件规则](../equipment/README.md#设备记录与容量)办理，B1 不再保存第二份容量表。收件与写入成功、读到正文分别记录。

发送和中继占用按未结工作计算。恢复时从已有原件与收件重建查找关系，从实际到达记录重建岗位索引。原消息的分段须与网络回执双向吻合。重试复用[发送规则](network.gd)，原尝试无法证明备用频道、设备写入缺留存依据或辨认范围不符时拒绝启用。原局与原档保留。


B1 的网络、查阅与采样各自推导操作。起步和读档共用同一推导，核对执行人、任期、频道、收件目标、手动条件、整句语音、交接对象及写入量。E5 按开始时的 C2 任职和实际设备核对，包括已结清但尚未领取的工作。读档复用同一时刻的任职索引，换任或恢复任职表即清除。

[收件记录](records.gd) 按段保留尝试号、实际频道、收件人、任期与到达时刻。同一报告共用阅读进度。目录、回放、存储、加工、查阅回执、岗位到达和命令适用性按对应段办理。原件频道决定起始发送，备用频道按原任期权限、重试序号和当时频道的备选表取得。读取时按本人当前授权复核。个人标记由第零段生成，按原件、发射、网络收件和当时任职核对完整有效集合，B4 仍只接收本人的有效快照。旧档仅有整份尝试号时，必须能唯一归属。有效标记欠缺实际收件依据、跨任期冒领或有效集合不符时退回 E1。

**T8 在办采样。** 等待中的任务不带读数。已经开始的采样按字段保存原仪器票据，只有不能留存的读数随票据保存即时内容。B1 核对订阅、目标、字段、任期与开始时刻，E5 从原测量核对版本、设备和读数。旧档若缺必要依据，退回候选局。报告仅走接收方授权快照，取消旧的报告分页。

**T8 的恢复。** [B1](service.gd) 通过 X4 的 `restoring` 区分新局与恢复。新局按生效时的任期、字段、频道、目标与期限办理。恢复时 [Sharing](sharing.gd) 先核对开局声明和原任期，再接收同一时刻的任职历史、动态订阅、撤销、下次采样微秒和已交付记录。动态订阅的受理与撤销在请求记录中直接保存操作、身份、任期和岗位，恢复只比对请求键，不按下标拆解它。即使尚未采样也不能漏行。下一次采样不得早于受理时刻和声明起点。尚未到起点时保持原起点，其余未来时刻最远为保存时刻加一个周期。游标保持受理与声明起点中较晚者的周期相位，停用记录可保留已过的游标。运行期间，调度中须有不晚于最早必需期限的唤醒，允许更早的请求唤醒。等待、执行、传播及岗位暂存的消息均须经尝试号关联原件。共享原件必须对应原订阅的签发人、任期、目标、频道和字段。接收样本及有效报告通过内部原件号追到实际发射和网络接收，核对尝试号、单元、接收人、任期、订阅、字段、时刻、值、精度和过时状态。有效接收记录也须有相应的最新字段。内部原件号不进入 B4 正文。旧档缺少必要的受理或送达依据时拒绝启用。C2 交任职历史，D1 按当时任职核权。原任期结束不会重办或续期。后续采样仍需有权分享给原目标。缺行、错任期或进度不一致退回 E1，保留原局原档。沿用 `battle-message-delivery/1`，无通信历史的迁移不能补造开局订阅。

T9 由[服务](service.gd)登记 X4 工作，E2 一起确认真实操作、设备消耗、刺激和待领项。B1 确认领取后由[传递](network.gd)、[原件访问](access.gd)和[共享](sharing.gd)分别推进。E3 的显示由 B2 [P11](../perception/recognition.gd)按同一人、同一次操作与作用结果交辨认片段。未被注意的部分没有正文。E3 分别维护每个保管方的操作与辨认进度。D2 按设备和身体资源排他，只有发起方能结束自己的占用。

C2 独立保管方可在 C2 入口声明消费 `E3.media`。通过 `submit.call(actor, term, mode, args, until)` 申请 `directory`（频道）或 `file`（引用、版本及可选片段和重读）。受理后返回操作号，失权、设备不可用或超期不开始。用 `cancel.call(id, actor, term)` 取消本方工作，`take.call()` 一次领走本方已结结果，按本人和任期交付。该入口无权写笔记、控制设备或领取 B1、B3 的结果。C2 已独立接入，B3 只领取本人实际辨认的部分。

T10 使用 [X2 共同保存](../communication/checkpoint.gd)。候选局须同时取得相同内容版本、时间、E2 序号、待领项、调度工作、任期和业务进度。暂停不推进操作。恢复后旧端口和旧页确认失效，未确认页可重领。v2 只迁移可证明没有通信活动的空历史，无法证明时拒绝候选，保留原局原档。终局或历史模式可由 `Battle.communication_history()` 取得当时的原件、投递、可见页、接触记录和共享样本，局内不能取用。

## R6 工作区接入

X4 绑定的 E2.evidence v2 在构建时只为本候选确实转换的旧空片核完整历史。同点按待件、认领、实际工作和闹钟逐笔核对。已发出的取件必须对应即时票、原主体与已成效果。缺项或余项退候选，不补发。设备原读数、J16 加工进度与 B4 披露仍按原方独立核对。

[共同切换及并行归属](../../openspec/changes/archive/2026-12-24-fix-runtime-dependencies-and-access/tasks.md#r6-实施依据) · [跨模块交接](../../模块概要设计/跨模块交接.md#x4-归档后第一批修复)
