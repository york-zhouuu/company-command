# B1 沟通与送达

[变更与双方接入](../../openspec/specs/battle-message-delivery/接入记录.md) · [模块分工](../../模块概要设计/跨模块交接.md#发射与送达) · [装配](../runtime/installation.gd)

B1 保存原话、谁实际发出了哪一段、它经什么渠道到达、接收人有权查阅什么、实际辨认出了什么。个人判断留在角色侧。连长没有收到回音时，不能查询对方的注意力、设备故障或后台投递进度。

**待调整的语音规则。** [整句听清或漏掉](../../HudaMarkdown.md#通信与个人所知)适用于收听。下文 v1 的 `part` 是提交方给出的片段，不能据此推定它恰好是一句话。句界、实际辨认和记忆交接见[待承接事项](../../模块概要设计/跨模块交接.md#修复与规则调整)。已完成的发射仍按原规则处理。

## 建局与使用范围

协议 `battle-message-delivery/1`，对局存档中的 B1 版本为 3。`modules.B1.version` 如提供须为 1。时间使用 X1 有效微秒，`until` 是首个失效时刻。未配置通信的对局没有默认频段、设备、任职或共享。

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

[安装方](../runtime/installation.gd)通过 `install_owner` 声明消费 `B1`，受信审批从出勤凭据返回 `observer`，并可限制 `term / uses / post / until / evidence`。内建方在装配前登记 `install_communication(role, approve)`，通过 `communication_input(role)` 获取同种签发函数。业务方在 `connect_owners` 获得 `resources.B1.call(proof, 1)`。没有本人资格或错误版本时不签发。[端口](../runtime/communication_access.gd)每次调用复核原审批和当前任期，换局重签。

- `request(op, args)` 的写入请求带非空 `id`，可给整数 `generation`。授权修订另带 `revision`。同一人、任期、签发方、岗位和用途内，重复同一请求返回原结果，异文返回 `conflict`。已撤销的精确摘录不能凭重复提交再取。`accepted` 仅表示受理。
- `progress(use)` 取得本用途游标。`take(use, cursor, through, limit)` 领取截至指定时刻的连续页，各项含 `id / at / data`。先按项持久采用，再 `confirm(use, cursor, next)`。未确认重领同页，空页不推进。`outstanding_page` 要求覆盖待领整页。`invalid_cursor` 取返回的当前游标，`obsolete` 重新获准后重绑。撤权收回旧页，确认不会触发设备回执。
- [记录](records.gd)保存原件、递交尝试、已到副本和本人片段。[交付记录](journal.gd)分人、任期、使用方和用途保存技术进度。已领一页无法替另一用途签收。

## 操作与反馈

| 调用方 | 操作和取用 |
| --- | --- |
| D1、C1/C3、D3、D5 | T1 `submit` 给 `kind / channel / target / version`，目标由 `kind / id` 构成。`parts` 为有序文字，`attachments` 每份带 `text / version`，可限 `audience / until`。`observed` 可未知。D5 的 `order / amend / cancel / progress` 交 `order / constraints`，D3 的 `assessment` 交结论依据。D1 接报告、求助、标记、持续公告、转达和回复。`retry` 给 `attempt`，从首段或 `from_part` 重新收费发送。`withdraw` 只停止未发部分。已发内容用新消息更正或撤销。 |
| D1、C1/C3 | `delegate` 记录 `condition / kind / channel / target / revision / until`，更高修订可 `revoke`。真正触发时另交 `advance / revision / basis`，凭签发方的 `evidence` 核准触发、内容和有效期。个人 `mark` 受本人证据的标记、时间与精度限制。私人目击不会启动共享。 |
| 原提交方 | T2 `delivery` 仅供 D1/D3/D5 技术处理。`returned` 只接真实返回的结果。`receipts` 可准许 `received / opened / played / button`。按键、回复、更正用 `reference` 或本人 `previous` 关联。回程仍需占用通道。口述 `retell` 由转述人署名。 |
| B3 | T3 用 B2 本人的 `link` 请求 `notice`，再领同名用途。只听见提示声不能取得正文。T4 可直接 `inspect` 指定 `channel`，目录也要实际查阅。`open` 按 `reference / version` 和可选 `parts / reread / until` 申请阅读或播放。`stop / resume` 传 `operation`。中断后按剩余片段核权。 |
| B3 | T5 `portions` 交实际目录、空目录、辨认的片段、可见出处和缺口。`finished` 仅表示查阅操作结束，实际辨认可能晚到。内部 `family` 仅用于同源关联，禁止展示或外发。按 `link` 与 B2 本人经历关联。听清的词由 B2 交付。T6 `reference` 带 `reference / version / use`。`bookmark` 只留引用，`onsite / quote / forward` 须带已读 `part`。`withdrawals` 收回失效引用和许可。转交 `forward` 或节选 `excerpt` 用 `source_version` 和有序 `permits` 再核权。 |
| C2 | T7 `appoint` 给 `actor / appointment`。只把限期岗位引用登记到 C2。`rebind` 依签发岗位取现任有权接触的引用，`deposit` 可按登记号查询登记状态。目录查阅仍经 T4。一次群发固定发布名单，持续公告按当前资格开放。 |
| E1、E5、D5、B4 | T8 `subscribe` 给 `subscription` 定义，`revoke` 给订阅号。E2 仅按授权提供位置、楼层和身体概况。人数和独立读数由 [E5 P7](../equipment/README.md#独立观测和-b4)经 bind_instruments 绑定。独立的 sample 操作只允许 D5 提供进度。提交 `subscription / field / value / at / version / precision`。不同来源并列，按各自采样时刻和版本判新旧。B4 从 `reports` 取已送达的标记、样本、过时或撤权通知。 |
| B3、X3 | T11 设备的 `processing` 可分别启用 `transcribe / summarize`。获准语音片段可以实时处理，B3 也能用 `process` 指定已存原件、版本、片段和用途。X3 只领 `process` 页的指定输入，`local_only` 禁止外送。`result` 带 `request / generation_key / version / part / receipt / text`，可附 `gaps`。`cancel` 或不可用关闭申请。只在有效期内采用。结果单列加工来源与缺口，显示与保存分开。未接调度时无替代内容。 |

## 时间、恢复与终局

**T8 的恢复。** [B1](service.gd) 通过 E1 的 `restoring` 区分新局与恢复。新局按生效时的任期、字段、频道、目标与期限办理。恢复时 [Sharing](sharing.gd) 先核对开局声明和原任期，再接收同一时刻的任职历史、动态订阅、撤销、下次采样微秒和已交付记录。动态订阅的受理与撤销在请求记录中直接保存操作、身份、任期和岗位，恢复只比对请求键，不按下标拆解它。即使尚未采样也不能漏行。下一次采样不得早于受理时刻和声明起点。尚未到起点时保持原起点，其余未来时刻最远为保存时刻加一个周期。游标保持受理与声明起点中较晚者的周期相位，停用记录可保留已过的游标。运行期间，调度中须有不晚于最早必需期限的唤醒，允许更早的请求唤醒。等待、执行、传播及岗位暂存的消息均须经尝试号关联原件。共享原件必须对应原订阅的签发人、任期、目标、频道和字段。接收样本及待领报告通过内部原件号追到实际发射和网络接收，核对尝试号、单元、接收人、任期、订阅、字段、时刻、值、精度和过时状态。有效接收记录也须有相应的最新字段。内部原件号不进入 B4 正文。旧档缺少必要的受理或送达依据时拒绝启用。C2 交任职历史，D1 按当时任职核权。原任期结束不会重办或续期。后续采样仍需有权分享给原目标。缺行、错任期或进度不一致退回 E1，保留原局原档。沿用 `battle-message-delivery/1`，无通信历史的迁移不能补造开局订阅。

T9 由[服务](service.gd)登记 E1 工作，E2 一起确认真实操作、设备消耗、刺激和待领项。B1 确认领取后由[传递](network.gd)、[原件访问](access.gd)和[共享](sharing.gd)分别推进。E3 的显示由 B2 [P11](../perception/recognition.gd)按同一人、同一次操作与作用结果交辨认片段。未被注意的部分没有正文。E3 分别维护每个保管方的操作与辨认进度。D2 按设备和身体资源排他，只有发起方能结束自己的占用。

C2 独立保管方可向 E1 订阅 `E3.media`。通过 `submit.call(actor, term, mode, args, until)` 申请 `directory`（频道）或 `file`（引用、版本及可选片段和重读）。受理后返回操作号，失权、设备不可用或超期不开始。用 `cancel.call(id, actor, term)` 取消本方工作，`take.call()` 一次领走本方已结结果，按本人和任期交付。该入口无权写笔记、控制设备或领取 B1、B3 的结果。C2 的独立调用待接入。

T10 使用 [X2 共同保存](../runtime/communication_checkpoint.gd)。候选局须同时取得相同内容版本、时间、E2 序号、待领项、调度工作、任期和业务进度。暂停不推进操作。恢复后旧端口和旧页确认失效，未确认页可重领。v2 只迁移可证明没有通信活动的空历史，无法证明时拒绝候选，保留原局原档。终局或历史模式可由 `Battle.communication_history()` 取得当时的原件、投递、可见页、接触记录和共享样本，局内不能取用。
