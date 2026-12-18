# 候选与范围

所有权重在本机加载。核对来源后仅使用配置、分词器和 safetensors，不下载执行项目外的模型代码，不进行训练、权重更新或合并。厂商参数量是模型标称值。社区版量化、对话模板和推理库会影响表现。实际文件及哈希见[本批清单](weights.json)和[旧对照清单](../zero-hour-context/snapshots.json)。

## 本次加测的通用模型

| 角色 | 来源 | 选择依据 |
|---|---|---|
| 增大 Google 系列的尺寸 | [Gemma 4 12B IT](https://huggingface.co/google/gemma-4-12B-it) · [Google 发布说明](https://blog.google/innovation-and-ai/technology/developers-tools/introducing-gemma-4-12B/) | 2026 年 6 月发布的 Unified 架构，约 11.95B 参数、256K 窗口。与 E4B 的 4.5B 有效参数、8B 含嵌入参数口径不同，见[官方模型卡](https://gemma.ai/models/gemma-4/model-card/)。 |
| 增大同一代 Qwen 的尺寸 | [Qwen3.5-9B 模型卡](https://huggingface.co/Qwen/Qwen3.5-9B) · [系列发布记录](https://github.com/QwenLM/Qwen3.5) | 2026 年 3 月与 2B、4B 同批发布，原生 262,144 token。用 9B 看同系列的变化。 |
| 尝试近期稀疏模型 | [MiniCPM5-15B-A2.5B](https://huggingface.co/openbmb/MiniCPM5-15B-A2.5B) · [OpenBMB 发布记录](https://github.com/OpenBMB/MiniCPM) | 2026 年 12 月 3 日发布，15B 总参数，每个 token 激活约 2.5B，标称 524,288 token。检验实际驻留内存和延迟。 |
| 给策略桌游模块提供相同底座 | [Qwen3-8B](https://huggingface.co/Qwen/Qwen3-8B) | 较早一代，按游戏模块指定的系列和尺寸选择。固定 4 位底座单独运行一次，与加载公开模块的结果配对。 |

## 能直接比较哪一部分

**Qwen3.5-4B Wargame**。[作者的仓库](https://huggingface.co/Koutouzov1973/Qwen3.5-4B-4bit-Wargame/tree/141a95d920d9b67a1e6a4cded30a3fb1109c5ce7)在 2026 年 4 月 15 日发布了可本地加载的 MLX 版本。[说明文件](https://huggingface.co/Koutouzov1973/Qwen3.5-4B-4bit-Wargame/blob/141a95d920d9b67a1e6a4cded30a3fb1109c5ce7/README.md)标注底座和量化信息，未披露训练数据、特定游戏规则、语言或胜率。只能称它为作者命名的 Wargame 版本。为核实差别，本机逐个比较了[通用版](https://huggingface.co/mlx-community/Qwen3.5-4B-MLX-4bit)与它的 924 个同名文本张量。93 个字节内容不同，全部位于编号 28 至 31 的四层。通用版另有 297 个视觉张量，测试没有输入图像。分词器词表和聊天模板校验值相同。[文件清单](wargame.json)和[差异名单](tensor-comparison.json)可复核。文件传输复用了本机相同数据块，完整 safetensors 的 SHA-256 与该发布版本一致。没有对权重做训练、融合或重数量化。

使用同一个 MLX LM 文本后端重跑这两个版本。原 Qwen3.5 4B 的 MLX VLM 成绩另外保留，检验推理库差异。配对检查两者 122 条固定输入的渲染后提示哈希和 token 数，后续动态回执与连续局允许根据前序输出变化。项目里两个通用版 Qwen3.5 4B 条目共用同一份权重。

**COS-PLAY 的 Diplomacy 决策模块**。这是有公开权重的战略桌游用例。[模型卡](https://huggingface.co/IntelligenceLab/COS-PLAY)将决策、技能选择和经验库分开提供。测试加载 `diplomacy/adapters/decision/action_taking` 的现成推理参数，保留底座本来的量化权重。网络前向计算时，216 个指定投影叠加该模块的固定输出。没有生成新的适配器。输入仍是本游戏的原话、证据和候选操作，未把其他桌游的行动规则或棋盘记录当作本游戏知识。结果只能回答这个决策模块跨游戏迁移到当前接口的效果，不能代表[完整 COS-PLAY 系统](https://github.com/wuxiyang1996/COS-PLAY)在原游戏的成绩。

**NanoJev 统一游戏版**。项目[原选型资料](../../openspec/changes/select-and-adapt-local-game-models/training.md)提到的[游戏候选打分模型](https://huggingface.co/C-Tianyu/NanoJev/tree/unified-games-v1)。底座为 Qwen3-0.6B，训练任务含迷宫、贪吃蛇等游戏，推理返回整个候选集合的相对分数。这里只用选择接口。发布的推理实现面向 PyTorch，在本机按该版本的输入编码、EOS 位置和注意力决策头用 MLX 实现前向计算。没有拿它评判文字口令或多轮对话，也没有用通用 Qwen 权重冒充它。未和原 PyTorch 环境做跨设备数值等价认证。

## 军事题材游戏与兵棋检索

- [OpenRA-RL](https://huggingface.co/blog/jadetan/openra-rl) 公开了即时战略游戏环境、工具调用接口和试验结果，未将这套环境当作独立语言模型参赛。

- [WGSR-Bench](https://arxiv.org/abs/2506.10264) 是以兵棋环境衡量战略推理的评测研究。论文给出评测任务和 Agent 设计。未找到可作为本组通用文字排长直接加载的同名小模型检查点，故不计为已跑模型。
- [Meta CICERO](https://github.com/facebookresearch/diplomacy_cicero) 有原游戏模型文件和专用代码，使用 Diplomacy 的棋盘、规则及谈判接口。没有把原游戏整套系统的胜率移作本游戏成绩。
- [RTS Arena](https://github.com/Nipale-ai/rts-arena) 提供本地模型对局环境。它调用模型，自身不能作为一套独立模型权重加入排名。
- [回合制对战专用模型](https://huggingface.co/GoldenGrapeGentleman1/battle-game-agent-full-sft) 读入既有对战协议，输出特定游戏的行动和换人指令。尺寸为 4B，和本次加大尺寸的目标以及本游戏的行动集合均不匹配。

本轮只在独立虚构游戏中验证角色认知、取舍、消息更正与合法候选选择。结论限于测试时的开源或开放权重版本，未评估现实军事行动能力。开放权重不等于各项目对商用、二次分发都采用相同条款。
