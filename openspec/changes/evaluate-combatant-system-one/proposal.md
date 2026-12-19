## Why

同一个守桥战斗员先听到枪声，随后亲眼看到人影，又在等待判断时看到对方倒地。他记得什么、手上在做什么、引擎此刻还允许尝试什么都在变，单次固定选择题无法回答他能否及时改判并影响战斗。

## What Changes

**状态　待你评审。** 本次仅提交评测设计。你明确同意开测前，不准备权重、不采集对局、不运行模型。下列均为拟议方案，无选型结论。

- **只看一个普通战斗员的 C3 快速判断。** 每次用本人当时可读的原话、观察、回忆、已生效任务及行动进度，从游戏引擎 C4 当次生成的可尝试选项中选一项。只返回稳定行动标识和可用分数。采用前重新核对，执行与伤亡交给游戏规则。
- **先看连续过程。** 拟从双桥交火中跟随同一名守桥员。分别检验本人新获知了什么、候选如何增删、什么时候应该改变选择、什么时候不该被旧消息带偏。示例和信息边界见[设计](design.md#同一名战斗员的一段判断)。
- **先有引擎证据，后有模型比较。** [进度图](../../../游戏架构图谱.html#progress)仍列 C4、C3 待开发。当前双桥代码能提供个人线索和规则交火，尚不能拿一个规则选中的目标充当全部选项。缺少引擎选项、个人材料或可复现的双方阵亡对照时，列出缺口并暂停相应评测，禁止手编菜单顶替。
- **以判断是否来得及、是否合理、是否真的有用为准。** 同一决策点先与现有规则比较，再从相同起点看行动、任务、受伤和阵亡如何变化。允许多个合理选择，区分判断失误、过期和现场执行失败。首轮允许得出“继续用规则”的结论。

### 首测名单与顺序

只纳入有专用决策权重、能本地读取文本并对请求中的可变选项直接给分的 System 1 模型。优先近期由厂商或其开源项目发布、代码与权重可核对的版本。下列三款模型卡均标注 Apache-2.0。月份按[Strands 发布命名](https://github.com/strands-labs/strands-decider)与 [T-Tech 发布说明](https://huggingface.co/blog/t-tech/t-decision-1)核对。

| 优先级 | 拟测的准确版本 | 为什么给它这个位置 |
|---|---|---|
| 1 | [StrandsAgents/strands-decider-E2B-gemma4-v2-2611](https://huggingface.co/StrandsAgents/strands-decider-E2B-gemma4-v2-2611) · 2026 年 11 月 | [AWS 发起的 Strands Labs](https://aws.amazon.com/blogs/opensource/introducing-strands-labs-get-hands-on-today-with-state-of-the-art-experimental-approaches-to-agentic-development/) 的专用决策版本。v2 最小档，支持每次传入 2–255 项，已验证默认窗口 32,768 token。先查复杂上下文能否保住早先约束和最新变化。BF16 权重约 10.3 GB，本机时延待测。 |
| 2 | [amazon/strands-decider-2B-qwen3.5-v1-2610](https://huggingface.co/amazon/strands-decider-2B-qwen3.5-v1-2610) · 2026 年 10 月 | 亚马逊发布的 1.9B 决策版，按选项打分，有 [Apple Silicon MLX 推理路径](https://github.com/strands-labs/strands-decider)。[配置](https://huggingface.co/amazon/strands-decider-2B-qwen3.5-v1-2610/blob/main/strands_decider_config.json)为 4,096 token。检验较短输入能覆盖多少真实决策、可节约多少等待。 |
| 3 | [t-tech/T-Decision-1-0.8B](https://huggingface.co/t-tech/T-Decision-1-0.8B) · 2026 年 12 月 | T-Tech 新发布的轻量决策模型，使用专门训练的选项标签评分。检验更小模型能否跟上频繁变化。公开评测侧重俄英，游戏原始材料上的适用性待验证。 |

三者都按**专用决策版本**核验。底座名称相同的通用聊天模型不能替代。语言跟随引擎实际输出，保留结构化文字和自由文本，不按玩家界面或本次对话语言选型。公开跑分和厂商硬件时延不作为本机结果。

### 继续选择的条件

| 候选 | 什么时候值得加入 |
|---|---|
| [Strands Decider E4B v2](https://huggingface.co/StrandsAgents/strands-decider-E4B-gemma4-v2-2611) · 2026 年 11 月 | E2B 在材料完整时仍反复漏掉关键变化，且本机能给约 16 GB 的 BF16 权重、游戏和运行缓存同时留足空间。用于同系列扩容对照。 |
| [T-Decision-1-2B](https://huggingface.co/t-tech/T-Decision-1-2B) · 2026 年 12 月 | 0.8B 足够快却经常混淆人物、时间或否定语义，进一步区分尺寸和任务适配问题。 |
| [Cloudflare Clef-Flash 9B](https://huggingface.co/Cloudflare/clef-flash) · [2026 年 10 月](https://blog.cloudflare.com/clef-decision-models/) | 需要另一家厂商的专用决策模型作能力对照，且游戏同机运行仍有余量时再考虑。 |
| [Kev-0.8B](https://huggingface.co/jaredpalmer/kev-0.8b) · 2026 年 9 月 | 需要与[原选型提案](../select-and-adapt-local-game-models/proposal.md)衔接时，按本方案重新取样。社区实现放入备选，旧实验不计分。 |

备选须另行确认。[TypeSafe Jev](https://typesafe.ai/blog/introducing-system-one-models-and-jev) 保留为[接口参考](https://api.typesafe.ai/docs)，本轮没有核实可供本地复现的官方开放权重。排除通用小语言模型、重排器、云端服务、指挥规划和引擎信息整理评测。全程冻结权重。

## Capabilities

### New Capabilities

- [`combatant-system-one-evaluation`](specs/combatant-system-one-evaluation/spec.md) 规定战斗员连续决策的取样、引擎候选来源、对照、时效和复盘证据。

### Modified Capabilities

无。沿用现有个人感知、记忆、模拟时钟和世界事实边界。

## Impact

本变更单独评审，补充[通用模型评测提案](../select-and-adapt-local-game-models/specs/model-release-evaluation/spec.md)中的战斗员子集。保留原候选顺序、其他角色需求和开发分期，不修改既有提案、正式规格、游戏、架构图或旧实验。未来只在已有能力具备时使用独立游戏的记录与裁决入口。没有把 C3、C4 或 X3 的开发并入本提案。

**请先对齐三件事**　是否以双桥普通守桥员为首个对象，是否认可首测三款及顺序，是否同意按[可接受选择与时间判据](design.md#如何判定一次选择)评审。确认方案前，全部[实施任务](tasks.md)保持未开始。
