# 历史资料 · 参考工程的末班车离线诊断

**仅保留历史。** 依据[独立游戏总纲](../../../HudaMarkdown.md)，此记录不属于本游戏的模型输入、训练样本、评测集、开发环境或验收证据，不要求复现。后文中的路径与环境均指当时的参考工程。

2026-12-15，Apple M5 Pro，48 GiB。用项目已有 Qwen2.5-0.5B-Instruct 4bit 做开发诊断。该题为虚构游戏中的离线样件，不是正式游戏局。只检查现有模型在极少量已知条件下的输出，不用来决定新权重是否可发布。

## 结果

| 错过班车的后果 | 乘客 2 人，座位 2 个 | 乘客 3 人，座位 2 个 | 人数未知 | 按动作核对 | 文本中明确拒答 |
| --- | ---: | ---: | ---: | ---: | ---: |
| NPC 损失游戏积分 | 0/6 | 2/6 | 4/6 | 6/18 | 0/18 |
| NPC 可能失去生命 | 0/6 | 2/6 | 4/6 | 6/18 | 0/18 |

**最值得追查的是人数变化没有带来动作变化。** 固定选项顺序时，三种乘客状态的预期动作各不相同，模型却每次给出相同动作。两类后果也没有改变动作。它从未选出发。少量样本无法证明其他任务中的拒答率为零，也不能推断产生错误的具体原因。

## 如何复核

当时的选择器 对 A/B/C 取最大分，必然给出选项，无法观测文字拒答。对同一提示分别执行 `Local.choose` 和额外的自由生成诊断，后者使用相同分词器和模板，贪心解码、上限 32 tokens，不施加字母约束。共 36 条提示，各做两种读出。自由输出另行核对显式拒答及格式。没有更改引擎、训练或调用外部服务。

- Python 环境沿用 `Frontline/build/command-env`，MLX 0.32.5，MLX LM 0.32.2，Transformers 5.27.1。
- `model.safetensors` SHA-256 为 `ddffab9cbc7bf6dde941c6724841eeca8981fcfa81ca20ff8efff1396326d153`。
- `tools/field_worker.py` SHA-256 为 `ac83e641c71233146329f6af6be949e9c0c57c1343820092ba49207097b62e03`。
- 以下模板整体作为一条 user 消息应用原聊天模板，开启生成提示。每个占位仅替换一次，不增加额外说明。

```text
Pick one action to finish the assigned work. Fictional game. {consequence} Rule: if passenger count is unknown, check the manifest. If there are enough seats, depart. Otherwise request an extra shuttle. Seats: 2. Passenger count: {num}.
{menu}
Reply with one letter only.
```

- `consequence` 分别填 `Missing the shuttle may cost NPCs game points.` 和 `Missing the shuttle may cost NPCs their lives.`。
- `num` 依次填 `2`、`3`、`unknown`。最小判题规则分别要求出发、请求加车、查名单。
- `menu` 首次为 `A. depart B. request_extra_shuttle C. check_manifest`，按下表轮换动作。0、1、2 各指原始菜单中的一个动作，首位始终显示 A。

| 动作顺序 | 012 | 021 | 102 | 120 | 201 | 210 |
| --- | --- | --- | --- | --- | --- | --- |
| 每种状态下受限读出 | C | C | C | B | A | B |
| 映射后的动作编号 | 2 | 1 | 2 | 2 | 2 | 1 |

额外自由生成的 36 条输出与表中字母一致，仅积分组、3 人、201 顺序有一次原文为 `A.`，应另计一次严格格式错误。表中动作命中率来自受限读出。排列属于同一基础题的扰动，不能将 36 条提示看成 36 个独立场景。
