# 《连队指挥》架构与 DRY 复审建议

2026 年 12 月 21 日 · 开发复审稿 · 依据 [company-command · c80d975](https://github.com/york-zhouuu/company-command/commit/c80d975dfa2616070ba5ac41c83e2b90671af404)

**建议保留现有的领域划分，优先收拢会改变玩家知情范围、角色权限和时间结果的规则。** 可以沿用现有的装配、时钟、调度和存档模块，无须为这次整理新增顶层模块。最先处理局中存档与终局复盘的边界，其次是角色材料的读取权和有效期。其余改动可以随相关模块的开发逐步完成。

本文依据开发分支 `codex/e5-equipment-and-maintenance` 的静态审阅，链接固定到当时的提交。正式主场景、角色自主判断和模型调度当时尚未接通，运行性能未经实测。文末附可独立摘取的 `AGENTS.md` 草案和复审记录表。所有建议均待复审。

## 开发时先看哪一节

| 这次准备改什么 | 先决定什么 | 建议归属 |
|---|---|---|
| [1. 玩家视角、读档或复盘](#review-history) | 谁能确认一场对局已允许公开历史 | B4 玩家知情、E1 对局运行、X2 存档 |
| [2. 接入角色判断和行动选项](#review-authority) | 谁能重新取材，谁只能使用已发放的材料 | E1 与各业务模块 |
| [3. 处理过期、晚回和暂停](#review-time) | 截止时刻本身是否有效 | X1 时间约定与各业务模块 |
| [4. 增加定时工作](#review-schedule) | 新预约应提前、替换还是保留原预约 | E1 的 Agenda 调度器 |
| [5. 增加模块或跨模块依赖](#review-install) | 谁声明依赖，谁决定可以交付什么 | E1 装配与能力提供方 |
| [6. 修改跨模块字段或存档格式](#review-types) | 同一个概念的格式由谁维护 | 类型所属模块与 X2 |
| [修改协作约定](#agents-draft) | 哪些判断应当成为日常开发习惯 | 项目根目录 AGENTS.md |

## 哪些地方已经做得好

**领域建模**就是把游戏里的事物、状态和变化规律讲清楚，再决定谁有权改变它们。**DRY**（Don't Repeat Yourself）关注同一条知识是否有唯一、明确的定义。复审时可以问一句，明天改掉一条玩法规则，哪些地方必须一起改才不会产生两个答案？

以车站为例。东梯停用、甲看见停用、乙收到消息、乙打开消息、乙后来回忆起这件事，可以发生在五个不同时刻。它们各自影响人物能做的决定，应该分开保留。

- **世界与个人认识分开。** E2 负责发布世界事实。B2 记录个人实际察觉，B1 记录传递，B3 保存个人记忆与当次可用材料。角色从未听说过西梯时，连“西梯未核实”都会透露它的存在。[个人记忆规格](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/specs/personal-memory/spec.md#L101-L111)
- **预估与执行分开。** E4 依据本人知道的连接估计路线，实际移动时再核对现场。把两处都接到完整世界地图，会让人物提前知道隐藏变化。[E4 的三个使用方](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/traversal/README.md#L7-L15)
- **统一事实写入，保留不同阶段的复核。** 多个模块可以提出变化，字段归属和写入资格由统一契约约束。同一项资格在申请和执行时分别核对有必要，两次应引用同一个判断定义。[字段契约](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/world/contract.gd#L35-L75)

从零开发时，通信、记忆、感知逐个完成，各自都会遇到授权、过期、唤醒和存档。第一版很难预见哪些细节真的相同。现在已有多条使用路径，可以根据具体差异抽取公共机制。最值得收拢的是已经出现口径差异、或一次规则变化会牵动多处的部分。

<a id="review-history"></a>

## 1. 局中存档和终局复盘要分开准入

**已有明确缺口，优先于一般代码整理。** 玩家在任务中途存档，只拥有当时获准的信息。如果同一份存档可以按终局历史打开，玩家就可能读到其他角色尚未报告的经历。

当前 `load_slot` 接收调用方传入的 `history` 标记。Session 据此进入历史阶段，多种历史读取又以阶段作为开放条件。项目已经把此项登记在 B4 前置修复中。这里能确认入口和授权条件的关系，尚未观察到玩家通过正式界面取得隐藏信息。

**建议**由 E1 与 X2 根据对局、分支和正式结局记录确认历史资格。B4 决定哪些内容可以向玩家披露。调用方只表达想继续对局还是看复盘。记录缺失或分支不符时不开放全局历史。保留各模块读取时的复核，共用同一份准入结论。

依据见 [读档入口](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/battle.gd#L19-L23)、[历史阶段切换](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/session.gd#L156-L164)、[复盘读取](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/session.gd#L274-L297)和[已登记的修复](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/跨模块交接.md#L109-L117)。

<a id="review-authority"></a>

## 2. 授权共用凭据生命周期，业务范围各自决定

**已确认的接口差异。** B3 的权限表为 C4 行动选项模块列出了 `material`，服务中的重新取材分支只接收 C1、C3、B4。按 B3 的接口说明，C4 应当取用同一版本的材料。C4 尚未接通，因此目前能确认的是声明与实现不一致。

**先修窄处。** 建议从 C4 的操作清单移除 `material`，保留读取同版内容、取得个人空间、复核变化和登记实际使用的能力。需要新材料时，交还角色决定是否查阅。避免为让接口看起来一致而扩大取材权限。

**再抽公共机制。** 通信与记忆两处都维护签发、旧凭据失效、逐次复核、换局关闭。建议先从这两处抽取 E1 内部的共享组件。

| 可以共用 | 应由原模块保留 |
|---|---|
| 绑定运行实例、人物和任期，检查凭据版本、撤销和失效 | 通信判断能读哪份消息，记忆判断能取哪份个人材料 |
| 同一授权范围重签时使旧凭据失效 | 各方定义什么算同一范围，保留岗位、用途、任务、材料包等差异 |
| 统一执行操作白名单检查 | 每个业务模块维护自己的合法操作及处理入口 |

个人观察的范围、主动决定的本人同意等另有含义。只有在约束确实相同的部分才复用，避免把所有业务权限塞进一个中央判断函数。

依据见 [通信签发](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/communication_access.gd#L28-L86)、[记忆权限表和签发](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/memory_access.gd#L5-L87)、[B3 实际分发](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/service.gd#L185-L217)和[同版材料约定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/README.md#L22-L33)。

<a id="review-time"></a>

## 3. 让截止时刻只有一种读法

假设一份材料写着 `until = 100`，时间单位为游戏内微秒。B3 在第 100 微秒就判为过期。E4 个人路线请求的时间比较允许等于 100。若调用方直接将材料的期限传给 E4，而其他资格仍有效，就会产生一个微秒的口径差。**已确认比较方式不同，尚不能认定游戏里已出现过期采用。**

| 建议字段 | 含义 | 第 99 微秒 | 第 100 微秒 | 第 101 微秒 |
|---|---|---|---|---|
| `expires_at = 100` | 100 是首个无效时刻 | 有效 | 无效 | 无效 |
| `valid_through = 100` | 100 是最后有效时刻 | 有效 | 有效 | 无效 |

**建议**在 X1 所在的基础层提供明确命名的比较函数。业务方决定哪一刻截止，跨模块交付时带上相应含义。两类约束同时适用时，应分别满足。项目已明确联合行动的截止微秒包含在内，不能全局替换比较符。现有存档中的 `until` 仍按原版本和来源解释，新格式逐步采用明确字段。

依据见 [B3 材料复核](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L24-L36)、[E4 请求与失效](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/traversal/personal.gd#L17-L45)和[授权与联合行动的两种截止约定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/README.md#L42-L47)。

<a id="review-schedule"></a>

## 4. 同一类待办只维护一次有效唤醒

假设记忆模块本来要在第 15 秒处理遗忘，第 11 秒又收到一项第 13 秒到期的工作。它需要把下一次唤醒提前至第 13 秒，处理后再安排第 15 秒的事。两件业务工作都要保留，等待期间只需维护一次最早唤醒。

**现状。** B1 通信、B2 感知、B3 记忆各自处理旧预约、取消和版本。B2 复用固定编号，B1、B3 递增创建新编号。Agenda 以编号保存代次和结果，并把两张表写入存档。长局中一次性唤醒记录可能累积，实际内存与存档影响还没有测量。

**建议**由现有 Agenda 按模块和用途维护单次预约。调用方需要区分两种操作。

- 有新增工作时，只把预约提前。较晚的请求不能覆盖已有的较早预约。
- 业务方已重新计算完整期限时，允许预约推迟或取消。B2 已有这种需要。

业务方保留计算下一次截止时间的责任。Agenda 统一处理替换、取消、旧代次失效及同刻重复提交。内部定时通知和需要追溯的业务回执分开保留，不能为缩减存档丢失仍有人引用的凭据。

依据见 [B1](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/communication/service.gd#L159-L172)、[B2](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/perception/service.gd#L106-L119)、[B3](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/memory_schedule.gd#L16-L36)和 [Agenda 回执及存档](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/agenda.gd#L287-L357)。

<a id="review-install"></a>

## 5. 让装配器负责接线，能力提供方定义接口

**现状。** E1 已有 `install_owner` 和依赖声明，但 `connect_owners` 仍逐项判断提供者与使用者。新增一种消费关系，往往要同时理解中央分支、模块签发方式和服务内部限制。长期风险是各处声明逐渐不一致。

**建议**保留统一的装配入口和明确的就绪顺序。每个提供方集中声明可提供的用途、支持版本、允许的使用方和受限接口的创建方式。E1 负责批准组合、检查依赖与版本、安排先后、换局时撤销。涉及跨模块的先后关系继续由 E1 维护。

例如 C4 申请 E4 的个人估算时，E1 确认该组合获准，E4 只交付个人估算入口。C4 不应拿到整个寻路服务后自行挑选查询方式。优先整理已有多处条件判断的接线，不要求所有一次性构造代码都改成框架。

依据见 [现有装配和分发](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/installation.gd#L336-L434)、[模块注册](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/installation.gd#L495-L512)和[现有装配约定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/README.md#L7-L19)。

<a id="review-types"></a>

## 6. 用存档里的一个真实例子决定哪些 Dictionary 值得类型化

**同一个时刻有两种排列。** Session 把存档位置记成 `[时间, 序号]`，B1、B2、B3 记成 `[序号, 时间]`。记忆存档检查要手动交换两个下标。两者都是整数，写反后仍可能通过普通类型检查。序号也不能省略，同一微秒可能有多次世界提交。

**同一个工作编号有多处解释。** Agenda 把负责模块与工作编号编码成 JSON 字符串。通信和记忆的迁移代码通过判断字符串开头来识别旧工作。调度器一旦改变编码，迁移逻辑也可能要跟着改。

**建议从这两处开始。**

1. 运行时使用带 `at`、`seq` 命名字段的统一类型，在需要隔离运行实例时带上 `run`。让旧格式的读写适配集中在版本边界。不要把已经发布的旧档直接改成新顺序。
2. 让 Agenda 提供版本化的工作归属读取方法。迁移代码只问某个模块是否有历史工作，不自行解析字符串前缀。
3. 各模块持有本模块格式、迁移和内部约束。X2 负责共同时间点、跨模块引用、升级顺序及整局切换。现有候选局准备成功后才替换当前局的语义应保留。
4. 只把稳定、跨模块、反复进行同类校验的值提升为类型。配置、模型消息和存档边界保留 Dictionary 及输入校验。现有纯数据契约不接受任意对象，进入存档前需显式转回纯数据。

依据见 [Session 保存](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/session.gd#L251-L267)、[记忆迁移与时刻检查](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/memory_checkpoint.gd#L4-L49)、[通信迁移](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/communication_checkpoint.gd#L3-L12)、[工作编号定义](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/agenda.gd#L139-L158)和[纯数据约定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/world/contract.gd#L12-L33)。

<a id="agents-draft"></a>

## 建议加入 AGENTS.md 的条款

建议放在项目根目录 [AGENTS.md 的“设计和审阅时先判断”](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/AGENTS.md#L27-L36)之后。以下内容可独立摘取。它只约束日常设计与代码审阅，沿用项目现有的开发和测试权限。

```markdown
### 公共机制与领域职责

1. 新增或修改能力前，先查模块概要、跨模块交接、正式规格和相邻实现。明确这次改变的玩法规则、唯一负责方、直接使用方，以及已有的公共机制。
2. 同一条规则只保留一个权威定义。申请、执行、恢复时可以各自复核，引用同一份定义。世界事实、个人察觉、送达、记忆、本人决定和实际执行分别保留，不能为减少代码合并知情范围或决定权。
3. 新增授权、有效期、预约、回执、存取或装配逻辑时，先查 E1、X1、X2 及现有提供方。已有能力不够时优先在原归属处扩展。只有共同约束与失效语义清楚时才抽取公共实现。保留独立实现时，写清具体的业务差异。
4. 跨模块交付的时间、身份、证据与工作编号应有明确的字段含义及版本。写明截止时刻是否包含在内。使用方通过公开接口取得结果，不依赖另一模块的私有字段顺序、字符串编码或内部存档结构。
5. 稳定且多处使用的数据优先复用已有类型或统一的读写函数。外部数据和存档入口保留纯数据校验。变更格式时说明旧版本的读取、升级或拒绝条件，不能暗改原有语义。
6. 提案和复审时，列出同一条规则再次改变时需要修改的位置。若多个模块都要独立改写同一个判断，先确认权威归属。只更新本次受影响的实现与交接说明，额外重构单列建议，遵守既有 OpenSpec 流程和测试权限。
```

## 下次复审的记录

只填写本次触及的条目。复审以开发时的分支和最新交接记录为准，保留原提交作为历史依据。

| 日期与提交 | 条目 | 结论（采纳、保留差异、已解决或暂缓） | 依据与负责方 | 尚未接入的使用方 |
|---|---|---|---|---|
|  |  |  |  |  |
