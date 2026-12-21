# 《连队指挥》AI 自主性与涌现能力审查

2026 年 12 月 21 日 · 独立审查稿 · [开发分支快照 c80d975](https://github.com/york-zhouuu/company-command/tree/c80d975dfa2616070ba5ac41c83e2b90671af404)

**这套设计允许下属想出开发者没预先写下的办法。现有代码能让人获得不同的经历，也能让已决定的行动在条件变化时继续或受阻。角色自己发现问题、选择办法、等回音、再调整分工的过程尚未接通。** 因此，目前可以肯定的是角色有了各自的判断依据，尚不能说他们会自主完成委派，或已经形成了信任、默契和习惯。

玩家把接人任务交给班长，能不能放心转去忙另一件事？我会先看下面四处。第一处已有明确的实现问题，后三处是判断和指挥模块接入时的关键取舍。

| 玩家可能遇到的现象 | 从现有实现和约定看，原因可能在哪里 | 建议先处理什么 |
|---|---|---|
| 乙只是回应原话，班长却拿到标有“分歧”的材料 | 通信把几类消息都关联到原件，记忆在匹配到旧引用后统一记作冲突 | 分清引用、回应、更正和个人异议 |
| 角色已看见新线索，却一直没有机会重想 | 已有的变化通知只跟踪指定记录。独立出现的新线索和约好的复查时间还需要有人负责 | 在成员和指挥判断接入前，明确哪些事值得让谁重想 |
| 角色很会选路，却从来想不到问别人 | 个人寻路能提供路线，查资料、求助和报告要由行动选项与人物判断共同支持 | 先确定有哪些不同做法，再比较具体路线 |
| 有人说“我去问”，其他人就以为接人的工作已经移交 | 实际通信、个人理解、正式责任各有归属，责任管理还未接入 | 让询问、答应协助、接受交接分别留下依据，原责任有明确去向才解除 |

[车站委派](#station) · [实现到了哪里](#evidence) · [判断前的三个问题](#judgment) · [谁能决定什么](#agency) · [可能出现的群体行为](#emergence) · [人物如何成长](#learning) · [开发取舍](#decisions)

### 阅读范围

以 `codex/e5-equipment-and-maintenance` 的上述提交为准。[项目交接](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/项目交接.md#L9-L27)、[模块进度与实际接入](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L125-L146)和正式运行入口用来判断当前能力。[项目规则](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/HudaMarkdown.md#L39-L49)与[跨模块交接](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/跨模块交接.md#L69-L110)用于处理新旧规则的差异。早期提案与[六个核心问题](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L1-L7)用来理解意图，并单列尚待决定的部分。

这是静态审查。文中的车站情节沿用项目已有设计，用于解释玩家与角色的选择。没有运行游戏、模型或测试。已具备某种机制，只能说明相应行为有实现基础，出现频率、实际效果和玩家感受均未知。

<a id="station"></a>

## 一、东梯停用后，谁还记得要把人接回来

沿用[车站委派](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L483-L514)。连长把“到二楼办公室接小周”交给一班。班长安排甲接人。甲只看见东梯停用。乙知道怎样联系小周，甲不知道。这里最有意思的决定，可能是班长让乙询问小周能否自行下楼，让甲留在大厅接应。

这一办法无需预先写成“东梯停用时执行方案二”。它来自三个人各自掌握的一部分情况，几次有目的的沟通，以及对原任务的不同理解。

| 时刻 | 当事人还需要决定什么 | 已有的支持 | 尚缺的行为 |
|---|---|---|---|
| 甲发现东梯停用 | 留在原处观察、翻旧图、找人问、报告困难，哪些能同时做 | 感知能留下个人片段，记忆能保留来源、时刻和地点 | 行动选项模块 C4 列出本人可尝试的方法，成员判断模块 C3 选择并发起。引擎不能替甲发现西梯 |
| 甲报告“东梯不通” | 说自己看见了什么，是否同时索取资料 | 通信能按范围发送，收件与实际读到的内容分开 | 甲主动决定说什么，班长只据已收到的内容作判断。东梯停用不能推出整栋楼没有其他路 |
| 乙说“我去问问小周” | 乙愿意帮到哪一步，是否影响自己的工作 | 可以传递请求和答复，部分协作动作已要求逐人同意 | 确认谁只负责询问，谁还负责接人。乙答应打听，甲的职责仍在 |
| 班长等不到乙的回复 | 继续等、追问、另找人，还是改用其他办法 | 有时钟、通信和记录已知材料的机制 | 班长自己保留复查时间和理由。沉默只说明尚无回音 |
| 小周已经在楼下 | 会合以后能否直接办完交接 | 设计区分目标、原话、明确限制和实际完成 | 若二楼只是上次所知位置，可以调整方法。若必须由办公室人员当面确认，班长不能自行免除条件 |
| 需要借用其他班唯一可用的资源 | 谁可以接受另一个任务被耽搁 | 有局部占用和权限复核能力 | 把无法兼顾的承诺和最迟决定时间报告给有权取舍的人，原班仍做能继续的部分 |

**玩家交代要做成什么、哪些条件不能改，下属决定用什么办法。** 路线变化仍能按时完成时，下属可以自行处理。预计延误但仍在授权范围内，玩家需要获知影响。只有超出授权、必须牺牲另一项承诺时，才需要玩家回来选择。[设计中的打断条件](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L642-L652)

有一处新旧材料容易混用。[早期车站讨论](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L666-L674)允许玩家越级给普通成员直接派工。[当前交接指南](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/项目交接.md#L34-L40)已明确退出这个例子。按[最新的发令范围](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/跨模块交接.md#L324-L329)，玩家可以联系普通成员，正式委派要核对排长、班长、直属岗位和有效代理资格。上表中给甲安排工作的是班长。这项玩家侧规则仍待 B4（玩家知情范围）等模块实施。

<a id="evidence"></a>

## 二、沿正式入口看，角色现在能做到哪一步

[游戏入口](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/README.md#L5-L14)明确写着尚无自动开局、正式主场景或角色行动发起者。沿 [Battle 建局](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/battle.gd#L25-L36) 到 [Session 的默认装配](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/session.gd#L29-L35)，可以看到[感知和通行等模块的注册](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/installation.gd#L41-L48)，以及[通信、记忆与行动的实际接线](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/installation.gd#L273-L296)。同一个文件也为将来的角色提供了[取材、观察、决策和估路入口](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/installation.gd#L382-L417)。声明谁将来有权调用，并不能证明今天已经有人发起选择。

| 角色能力 | 现在的代码具体做了什么 | 自主性到哪里为止 |
|---|---|---|
| 注意到不同的事 | [感知按强度、持续时间、焦点和负荷分配注意](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/perception/attention.gd#L84-L169)，[实际察觉才发布](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/perception/service.gd#L185-L225) | 已有个人差异。[主动转向观察](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/observation.gd#L8-L39)有时间和方向限制，尚缺决定“我现在要多看一眼”的角色 |
| 形成和修正印象 | [记忆按本人领取观察、已读内容和撤回](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/sources.gd#L26-L81)，[按细节遗忘](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/experience.gd#L141-L185) | 日常维护已接。主动查证、回忆与巩固需要[本人发起](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/service.gd#L275-L284) |
| 相信、怀疑或要求澄清 | [个人解释入口](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/work.gd#L71-L117)能记录立场、引用、猜测和使用回执 | 有地方记录“我不信”，尚无正式角色根据经历决定“我为什么这次不信” |
| 想到可能的做法 | [个人地图](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L147-L199)、[设备方法](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/equipment/workshop.gd#L14-L37)和[已知条件下的照护方法](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/resources/medical_catalog.gd#L95-L112)分别提供信息 | 这些来源只回答各自范围的问题。把询问、等待、查证、协作与实际动作放在一起比较的 C4 待开发 |
| 选定并执行 | [本人决定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/consent.gd#L156-L208)能约束部分协作，[执行方](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/occupancy.gd#L146-L221)能开始、停止、等待许可或继续 | 已有“收到决定以后”的机制。C3 尚未根据材料选出这次决定 |
| 指挥别人、接受交接 | 通信区分[报告、请求、正式令和回执](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/communication_authority.gd#L1-L48)，[任期和部分已有职责](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/consent.gd#L350-L366)可以复核 | C1 分工、D5 持续管理责任、D3 验收仍待开发。发出消息和任务完成分别需要证据 |
| 长期改变做法 | [个人档案](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/people/personal_files.gd#L16-L34)可装入获准延续的经历，[自感入口](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/people/felt_response.gd#L22-L40)会报告生效反应 | 尚无从经历自动形成长期合作偏好、个人方法和压力恢复全过程的实现 |

[进度表](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L96-L114)把 C4、C3、X3、C1、D5 和 D3 都列为待开发。模型只承担其中一部分判断。即使明天就能得到一个很好的答案，仍需知道这个人为什么此刻要想、能改变哪些事、如何把结果交还给他。

**有些自动行为正好能维护人物的自主性。** 设备可以在[本人事先批准的对象、任期、通道和期限](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/equipment/endpoint.gd#L49-L65)内，依[用途、风险和剩余额度](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/equipment/capabilities.gd#L106-L122)切换允许的备用模式。这是在执行此前的决定。要改收件人、扩大代价或改掉原先的目的，才出现新的取舍。

<a id="judgment"></a>

## 三、哪些处理可能提前影响角色的选择

### 1. 一条正常回复，有可能变成“说法有分歧”

**可以从源码确认存在这样的路径。** 假设班长先读到“甲在东厅等候”，后来又读到一条引用原消息的回复“我也看见他在东厅”。这两条话可以互相印证，当前材料却有可能把它们成组标为存疑。

| 经过哪里 | 源码中的处理 | 对判断的影响 |
|---|---|---|
| B1 建立引用 | [回复、按键回执、更正、改令、撤销和转述](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/communication/network.gd#L59-L72)共用 `relation` 表示所关联的原件 | 此时只知道两条消息有关 |
| B1 向本人交付 | [原件已读过、仍有对应引用时](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/communication/records.gd#L108-L129)，会交出 `relates_to`。消息本身仍保留种类 | 接收者可以知道这条话在回应什么 |
| B3 写入经历 | [实读片段进入记忆](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/reading.gd#L149-L165)后，[记忆形成](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/experience.gd#L103-L116)把匹配的旧引用加入 `conflicts`，并双向关联。这里没有再按消息种类区分 | 普通关联和本人明确提出的异议进入了同一组记录 |
| B3 组织判断材料 | [提取关联组](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L38-L60)后，[短文写出“说法有分歧”](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L62-L82)。[空间材料](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L173-L179)也会把冲突作为存疑依据之一 | 在相关记录可取用的条件下，模型还没判断，材料已带上分歧结论 |

这条路径需要收件人能把关联指向自己读过的原件，并且新旧记录在取材时都能使用。例如同一位旁听者先后读到了两条有关的群内消息。普通回信未必具备这个条件。这里确认的是代码语义，尚无实局中班长因此误判的记录。

**建议优先修这一处。** 沿用通信已经知道的种类和本人有权看见的引用。回复只表示回应，转述保留转述身份，更正说明修订了什么，撤销和改令的效力交正式责任方处理。本人确实提出异议时，才把“我不认同这条说法”记入个人判断。可以把相关原话放在一起，给人物保留发现矛盾、暂信或忽略的空间。[个人认识的正式边界](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/specs/personal-memory/spec.md#L71-L79) · [已有的材料整理原则](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L390-L406)

还有一个更小的差别。[结构化材料](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/experience.gd#L209-L218)可以带个人立场，现有短文会显示主观把握和分歧，却没有单独呈现 `stance`。若未来小模型只读短文，“我怀疑这句话”和“我接受这句话”可能只靠角色自述区分。建议在立场确实影响当前判断时，把它与所指的原话一并表达清楚。

### 2. 旧材料仍然有效，角色也可能有充分理由改主意

**已有依据是否过期，和眼下有没有新机会，要分开判断。** 甲原来只知道东梯停用。后来乙发来“我能联系到小周，马上要离开这里”。东梯的记录仍然正确，但甲现在多了一个有时效的选择。

[工作关联](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/work.gd#L26-L63)只把此次变化与已经关联的引用取交集。[材料复核](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L24-L36)检查本包是否过期，以及原先用过的各条记录版本是否变化。明确的更正、同一次经历或相似干扰[可能同时改变旧记录](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/experience.gd#L73-L116)。一条没有触及旧引用的新消息则可以不在通知里，旧材料的复核也仍可能返回 `current`。

这与[个人记忆的交接约定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/specs/personal-memory/设计交接表.md#L62-L63)相符。B3 承担已有材料的变化通知，角色方维护复查条件。后续接入如果只等“旧包失效”，就可能错过一次主动求助的机会。

| 什么发生了变化 | 谁应该处理 | 应当产生什么 |
|---|---|---|
| 已依赖的说法被更正、遗忘或失去访问资格 | B3 告知受影响的引用，原决定者复核 | 只重看受影响的判断，不重置无关工作 |
| 本人刚得知一个此前没有的机会 | 建议由 B3 交付本人新获得的内容，C3 对照手头意图，涉及本人的岗位安排时由 C1 判断 | 必要时补取材料，让本人决定是否追问。与任务无关的内容照常留存 |
| 约定的回音一直没来 | C1 或 C3 保留自己的预期和复查条件，调度器按时交回。D5 保留正式责任 | 重新考虑继续等、询问或另作安排。届时依然可以选择等 |
| 世界发生变化，本人尚未察觉 | 现场规则可阻止实际动作，感知与通信继续独立处理 | 不能因为后台知道原因就提醒本人改道 |

建议先明确“哪些新内容有机会进入本人注意、由谁判断它影响哪件事”。如果现有交付只能通知旧引用，新增用途应由记忆与判断两方明确承接。无需每收到一条消息都启动推理，也不要等角色恰好下次翻旧档案才发现时机已过。[复查与沉默](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L516-L528) · [时钟与个人决定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/HudaMarkdown.md#L39-L43)

### 3. 只有一条已知路线，仍有很多选择

通行与寻路模块 E4 的结果可以是[已知路线、仅有前段、无法定位、暂无已知路线，或尚未算完](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/traversal/search.gd#L152-L181)。[猜测出来的连接](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/traversal/search.gd#L66-L90)不会直接当成可走的路。这个区别很重要。若 C4 只把寻路返回的路线交给角色，甲在最需要查资料或问人的时候，反而可能无事可选。

| 甲当时知道什么 | 仍然有意义的取舍 | 哪种处理会提前替甲决定 |
|---|---|---|
| 只确认东梯停用，没听过西梯 | 看附近指引、询问可联系的人、说明受阻，或继续履行原地接应 | 提供“去查西梯”，或者因无已知路线直接放弃 |
| 旧图上有一条连接，今天没走过 | 试走、先核实、询问刚回来的人 | 把唯一已知路线自动当成强制行动 |
| 乙刚说能联系小周，且很快要离开 | 趁现在先问乙，或继续原计划。若条件相容，可边找边报告 | 先让甲在“找路或问人”中盲选，选了问人之后才透露乙马上离开 |
| 部分材料没放进这次短文 | 根据尚缺的范围补读、缩小问题，或在有限信息下作决定 | 把材料预算不足当成角色已经遗忘，或把删剩的一项当成唯一合法动作 |

**这里需要区分三件事。** B3 的[材料是否装得下](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L120-L145)、E4 的路线搜索是否结束、C4 是否已交齐本次有意义的做法，分别回答不同问题。只有原有规则确实要求执行且没有其他合法选择，才可以按强制动作处理。[C4 职责](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L511-L540) · [完整候选与分层选择的取舍](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L360-L385)

仓库里有一条相关的[既有离线研究记录](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/experiments/zero-hour-context/README.md#L30-L45)。原件已给出、索引还写着可调取时，Gemma 4 E4B 在 8 道题的 6 种排列中共 48 次都要求再查。固定一种排列，去掉查询选项后，自动通过从 0/8 变为 4/8。菜单确实影响选择，但题数很少，选项数量也改变了。它无法证明删掉查证会让角色更聪明，更不能当作正式游戏的表现。

建议让角色知道“手边已有哪一版、哪一段还没读、再查一次能多得到什么、需要耗时多久”。若原件可以重新核实，仍应保留重读权。[现有阅读进度约定](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/README.md#L26-L30)

<a id="agency"></a>

## 四、引擎可以代办到哪一步

**什么时候需要本人重新选择，取决于原来同意做的事有没有变。** 多走几步可能仍是同一件事。离开约定的会合点，哪怕只花几秒，也可能让另一项职责无人承担。[原设计里的查找边界](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L347-L358)

### 普通成员可以想办法，班长可以组合出新计划

| 角色 | 可以自己决定 | 不能越过的边界 |
|---|---|---|
| 普通成员 C3 | 在职责内换方法、主动观察、核对、请求帮助、报告或谢绝自愿协作 | 向乙求助不会释放甲的原任务。对有效命令有异议可澄清，单纯不信任某人不能自动解除命令 |
| 班长、排长 C1 | 用本人已知的信息组合步骤、分工、提出预期、决定何时复查，在职权内改派 | 不替下属提交主动动作，不把“已经发出”写成“对方已经接手” |
| 玩家连长 | 明确目标、硬性条件、优先顺序和例外授权，处理超出下属权限的取舍 | 不能直接切换成成员代走。按设计可看到的额外友军信息，不会自动进入班长的记忆 |
| 引擎和推理调度 | 引擎核对正式资格、占用和现场后果。X3 安排计算，按时交回答案 | 模型回复不能替代本人采用，超时也不能帮其他参与者同意 |

依据见[成员判断](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L481-L509)、[指挥判断](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L416-L444)、[玩家视角](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L381-L403)、[推理调度](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L1178-L1209)与[异议的边界](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L676-L682)。

[项目总纲](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/智能实时战术战略游戏-项目设计与系统架构总纲.md#L256-L268)把 Jev 类快速判断与指挥规划分开，[后续讨论](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L117-L129)进一步明确，班长也能快速选择，普通成员也能提出办法。决定怎么想与决定谁有权调人，是两个问题。

即便 Jev 类小模型每次只能从候选中选择，成员也可以先问人、按答复改主意、再发起协作。班长则需要把“让乙先联系、让甲留下接应、约定何时回看”组合起来。只要每一步都能提出、被别人独立响应并产生反馈，整套安排就不必出现在任何一张预写菜单上。[提案中的快速选择](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/changes/rebuild-character-driven-gameplay/specs/action-candidates/spec.md#L3-L19)与[自主规划](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/changes/rebuild-character-driven-gameplay/specs/autonomous-deliberation/spec.md#L3-L19)可以分别承接这两种自由。模型大小、输出是否为长文本，都不能单独说明角色拥有多少决定权。

### 协作代码里，三种动作的边界并不完全一样

| 已有入口 | 现在每个人同意什么 | 建议 |
|---|---|---|
| 联合入离座 | [D1 保存共同意图与每个人的期限、风险上限](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/consent.gd#L136-L208)。同意齐备后，[E3 处理轨迹、占用和技术续行](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/README.md#L46-L53) | 可以沿用。保持本人选择范围，重复计算路径不必再次征求同意 |
| 救援搬运 | [同一修订比较整份方案](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/rescue.gd#L50-L96)，其中[含参与者的相对运动路径](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/rescue_motion.gd#L24-L45) | 仓库已在[跨模块交接](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/跨模块交接.md#L207-L211)登记这处差异。按既定方向分开本人意图与执行路径，避免让判断模型承担运动计算 |
| 装备协作 | [参与者逐人同意同版工作](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/equipment_work.gd#L31-L100)，可中止或拒绝，新修订重新收集同意 | 保留换人、换物、改变风险和预算时的复核。不要把内部工序进度变化误当本人改主意 |

同样是停下来，[原地等待](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/reservations.gd#L35-L61)要由本人选择，[技术挂起](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/action/occupancy.gd#L195-L221)则可以由引擎续办。受阻、没察觉、暂时做不到、主动谢绝和已经失去资格，在玩家眼里可能都表现为“没有动”。即使最终动作相同，也要保留不同的来由，复盘才有意义。

<a id="emergence"></a>

## 五、这套机制最有可能长出哪些行为

本次把“自主”理解为人物能依据自己当时所知，在允许的范围内作出会改变后续的取舍。把“涌现”用在更窄的意义上，**各人只按自己的信息与责任行事，彼此的行动改变了对方接下来能做的事，最后出现了没有被关卡或统一规则直接指定的分工或局面。** 固定规则也能参与这样的过程。随机换一个答案、多调几次模型、一次自动绕行，都不足以单独说明发生了群体涌现。[项目对自主分工的原始讨论](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L99-L129)

| 现象 | 怎样从局部行为产生 | 判断 |
|---|---|---|
| 同一件事出现几种版本 | 有人亲眼见到，有人只收到一份旧报告，另一个人后来忘记了出处。每个人能复述的范围不同 | **已有形成差异的机制。** 注意、实读与遗忘都已接入。是否主动转述、怎样描述不确定性仍待个人判断 |
| 几个人都忙，交接却悬空 | 乙说去问，丙以为乙去接，班长以为已经换人。甲仍负有正式责任，却可能等错了消息 | **最值得优先支持。** 个人解释可以出错，正式责任必须可追。还缺主动表达、复查和实际交接 |
| 临时互助和自行分工 | 甲不能离开会合点，乙正好能联系小周，乙也要判断会不会耽误自己的事。两人能自愿拆开做，或因无人接手而请示 | **有协作和占用基础。** 发现机会、提出请求、独立答复和保留原责任仍需接通。名单里有乙不能算作乙愿意 |
| 信息孤岛与重复劳动 | 甲得知人已下楼却没有成功传回。另一人仍按旧计划去找，直到取得真正的回报才停止 | **传递差异已有依据。** 多人各自维持计划、取消和调整的机制待接。若由全局统一取消，玩家就看不到信息差的代价 |
| 谣言与集体误判 | 一段模糊的说法经多人转述，来源看起来不同，个体可能选择相信、追问或纠正 | **能保留转述和更正，尚无自主传播。** 隐藏的同源关系不能直接告诉人物，也不能由系统把三次转发包装成三次独立观察 |
| 默契、选择性信任与师徒关系 | 多次合作后，甲在资料核对上更愿问乙，在另一类事情上仍会自行确认。其他人只有通过说明、共同经历或训练才可能学会 | **属于长期可能性。** 还缺“本人看见结果、归因给谁、下次何时想起、遇到反例怎样修正” |
| 非正式带头人、惯常分工 | 多人在类似困难下主动向同一个人求教。该人可能成为事实上的协调者，也可能因过忙而请其他人协助 | **推断最远。** 要先允许人选择联络对象、拒绝协作、记住经历和改变偏好。被频繁请教不授予正式指挥权 |

判断依据包括[消息与回执](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/specs/battle-message-delivery/spec.md#L61-L89)、[个人印象与证据](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/specs/personal-memory/spec.md#L71-L79)、[自愿协作](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L487-L509)和[任务责任及在途版本](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L713-L740)。表中的群体结果是由这些约束推演出的可能性，没有一项被当作现阶段已经观察到的 AI 行为。

### 为什么“我以为他接手了”值得保留

[已有讨论](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L401-L408)里，乙说“我去问问小周下来了没”，丙转述成“乙去接了”，乙后来又澄清“我只答应问，没说去接”。这比给角色增加一个“健忘”属性更能说明系统能否产生故事。

- **乙知道自己的承诺。** 他可以报告问到了什么，也可能还未能联系小周，不能把“问过”当成“接到了”。
- **丙说的是自己的理解。** 允许他记错或表达不准确。通信系统保留他说过的话，不能替他把原话改正确。
- **班长依据自己实际读过的内容判断。** 他可能继续等、追问甲，或明确发起交接。澄清到了才有新依据，在此之前也能按自己约好的时间复查。
- **甲的正式责任独立存在。** 丙说“乙去接了”不会完成责任转移。只有真实的交接和适用版本才能改变谁负责，最后是否完成由[任务验收](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L650-L663)判定。

同一段误会，可能因为甲主动确认而很快消解，也可能因为几人都相信别人正在处理而持续。**值得玩家事后发现的是，大家为什么以为工作已经有人做了。** 若引擎在丙转述时直接替甲办完交接，这会变成规则错误。若引擎直接提醒所有人“丙说错了”，角色之间就失去了发现和修正误会的机会。

<a id="learning"></a>

## 六、角色会不会因为一起做过事而慢慢变得不同

### 记得、会用和学会，是三种不同能力

| 玩家看到的变化 | 现有依据与缺口 |
|---|---|
| 甲回到旧站，还记得大厅曾有指引 | [个人记忆能存取经历](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/service.gd#L239-L255)，[同人同战役能装入获准记录](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/people/personal_files.gd#L16-L34)。当前延续的条目只带文字、时刻和主观把握，人物完整关系与方法没有随之成套迁移。实际批准范围仍待 D4 |
| 甲知道乙以前在本站工作，决定先问乙 | [取材会考虑工作引用、关注、问题与线索](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L89-L115)。找到往事之后还要由甲判断它是否相关。“改建前在这里上班”不能自动推断乙了解今天的布局 |
| 甲到了另一座陌生车站，主动先找指引 | 这需要把具体经历概括为有条件的个人方法。已有[个人方法草稿和撤回的提案](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/changes/rebuild-character-driven-gameplay/specs/autonomous-deliberation/spec.md#L50-L57)，普通成员能否自创并长期保留仍在[讨论中](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L530-L542) |
| 新版本的所有角色更善于区分推测和亲历 | 这是通用决策能力的变化。即使共用同一套模型权重，只有甲经历过的事也不能自动成为乙的记忆 |

**最缺的一步，是角色如何得知自己上一次到底判断对了没有。** B3 能[记录看过、实际使用或放弃的材料](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/work.gd#L71-L79)，C3 的设计要求[保存选择和依据](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L495-L501)，D3 将来会知道事情有没有办成。三处记录各有用途。只有当甲本人看到效果、收到回报或完成核实，才有依据改变对乙的看法。若甲始终没有得知结果，世界可以结算成功，甲仍然可以不确定。

例如，乙说十分钟前东梯可用，甲到场却发现已停用。电梯可能恰好在这十分钟里停用。建议让甲在下次判断时区分“乙曾经准确描述旧状态”“我不知道他最近一次核实的时间”和“他上次只是转述”。只有本人能获知的差异才参与判断。别把每次结果不符都换算成乙的信誉扣分。[消息可信度的既有取舍](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L260-L264)

### 人物履历可以很丰富，人物判断只取当下有用的部分

玩家可以单纯为了喜欢一个人，去翻他过去和谁合作过、是谁带过他、哪一次交接让人印象深刻。这项价值独立成立。[人物档案](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L452-L469)与[个人记忆](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/openspec/specs/personal-memory/spec.md#L71-L79)允许保留不同的叙述。建议同一件事分别回答三个问题。

| 谁在看 | 适合保留的内容 |
|---|---|
| 玩家翻履历 | 获准看到的任职、共同经历、后来结果及当时的公开说法 |
| 当事人作判断 | 本人当时见过、仍能想起或能查证的内容，连同局限和疑点 |
| 继任班长接手 | 正式任务、有效承诺和获准的岗位材料。前任没说过的怀疑、私注和偏好留在前任那里 |

这样同一个人可以既是玩家眼中的可靠老成员，又是某位同伴心里“这类事情最好再问一句”的人。经历不会被压成一个全队共享的分数。

<a id="decisions"></a>

## 七、接下来最值得定下来的几件事

### 哪些可以按已有规则直接处理

以下是审查建议，保留[七期开发顺序](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L62-L70)。第一项有明确的代码依据，其余分别对应已登记的缺口和后续接入责任。

| 时机 | 建议与归属 | 保留的玩家体验 |
|---|---|---|
| 现在复审通信与记忆 | **B1、B3 分开消息关联和观点冲突。** 已有种类、原件引用和个人争议可以沿用。连同短文是否保留本人立场一起处理 | 玩家日后可以分辨是消息真的矛盾，还是人物理解不同 |
| 进入 C4 行动选项时 | **保留改变局势的做法。** 从同一份个人材料形成可行尝试，保留主动查证、联系、求助、等待、报告和并行机会。按原交接让 D1、E3 处理救援意图和轨迹的分工 | 人物可以自己创造新信息，有机会想到另一条解法 |
| 进入 C3、X3 成员判断时 | **明确重新判断的理由。** 区分本人新获知的机会、既有依据失效和自己约好的复查。晚回答案只重审相关部分。保留本人的选择、引用与后续反馈 | 角色能维持原计划，也能在关键事情改变时改主意。不会因为模型晚回就被强制同意 |
| 进入 C1、D1、D5、D3 委派时 | **让“我去问”“我愿意帮”“我已接手”“事情已完成”分别有依据。** 班长留计划和复查，D1 核权，D5 保存每位收件人的生效任务，D3 按约定认定结果 | 班长会追问和补位，连长只在确实需要取舍时回来 |

有两处依赖应在写相关提案时先对齐。

- **C4 排在 C3 之前，但需要一份有来源的个人材料。** [材料包核权](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/materials.gd#L15-L36)要求 C4 使用 C1 或 C3 的同一份工作材料，[实际取材分发](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/memory/service.gd#L185-L217)也由原申请方生成。当前[允许操作清单](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/game/runtime/memory_access.gd#L5-L8)仍列出 C4 的 `material`，与实际分发不一致。建议统一为 C4 读取同版材料和空间信息。后续使用方未接入时，如实保留状态，不靠关卡代填个人所知。
- **C3 排在 D5 之前，但判断能否帮忙要知道原有责任。** [C3 需要的当前任务](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L487-L499)和[各收件人的适用版本](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L713-L730)已有分工。若某一正式用途必须先读生效责任，就由 D5 提前交付该用途，C3 不另存一份会自行生效的命令表。班长兼任行动者时沿用同一人的经历，岗位计划和个人行动分别记录，不能一边答应留守、一边让另一个决策请求把同一个人派走。

### 哪些仍是产品取舍

| 尚未定案的问题 | 我的建议 | 代价与边界 |
|---|---|---|
| “去二楼办公室接人”里的地点是否必须到达 | 保留原话。若只描述最后已知位置，允许确认本人后就地会合。明确要求当面办理的地点必须保留 | 需要澄清真正影响交接的歧义，避免给每句话都加表单。[原文讨论](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/战略模拟引擎-六个核心问题与设计决策.md#L502-L514) |
| 两项有效职责发生冲突又暂时失联，先保哪一项 | 先履行能同时满足的部分。只有事先授予的处置权允许放宽相应限制，记录仍未解决的冲突 | 可能暂时停在关键一步。全局冲突优先级在[现有设计](https://github.com/york-zhouuu/company-command/blob/c80d975dfa2616070ba5ac41c83e2b90671af404/模块概要设计/模块概要设计.md#L734-L740)里仍未定案 |
| 普通成员能否自己形成长期方法 | 允许提出只对本人有效、可修订的经验。保存来源和适用条件，失败后可放弃。要让别人学会，仍需共同经历、交流或训练 | 有记账成本。先复用已有经历与决定依据，暂缓全队共享习惯、永久信誉分和独立的常驻总结模型 |

**最值得投资的能力是，让角色及时发现需要自己重新判断的事，并继续对原先答应的结果负责。** 车站案例里最有价值的结果可能很平常。甲还在接应，乙帮忙联系，班长记得等回复，连长一直在处理另一件事。后来翻看记录，玩家才发现这几个人自己解决过一次差点无人接手的误会。
