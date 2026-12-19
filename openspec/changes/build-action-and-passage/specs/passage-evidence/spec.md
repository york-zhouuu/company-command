## ADDED Requirements

### Requirement: E4 01 职责 · 分开规划和真实通行

E4 已知路线与现场通行 SHALL 分开规划和真实通行。

#### Scenario: 战场已损坏但无人发现

- **WHEN** 战场已损坏但无人发现
- **THEN** 规划仍按个人认识。

### Requirement: E4 02 管理对象 · 维护当前局部连接条件

E4 已知路线与现场通行 SHALL 维护当前局部连接条件。

#### Scenario: 同一段宽度变小

- **WHEN** 同一段宽度变小
- **THEN** 通行结果按新宽度计算。

### Requirement: E4 03 输入与输出 · 复用同一净宽规则

E4 已知路线与现场通行 SHALL 复用同一净宽规则。

#### Scenario: 人和随行物宽度不同

- **WHEN** 人和随行物宽度不同
- **THEN** 只能放行容得下的行动。

### Requirement: E4 04 运行规则 · 仅在接近时核对现场

E4 已知路线与现场通行 SHALL 仅在接近时核对现场。

#### Scenario: 远方下令

- **WHEN** 远方下令
- **THEN** 不提前报告阻碍。

### Requirement: E4 05 职责边界 · 不向角色显示完整导航

E4 已知路线与现场通行 SHALL 不向角色显示完整导航。

#### Scenario: 便道未找到

- **WHEN** 便道未找到
- **THEN** 候选无便道端点。

### Requirement: E4 06 异常情况 · 无可行路径保留失败

E4 已知路线与现场通行 SHALL 无可行路径保留失败。

#### Scenario: 便道也不通

- **WHEN** 便道也不通
- **THEN** 不会穿越断口。

### Requirement: E4 07 战斗验收 · 对照相同命令与不同桥况

E4 已知路线与现场通行 SHALL 对照相同命令与不同桥况。

#### Scenario: 首场交火破坏接近段

- **WHEN** 首场交火破坏接近段
- **THEN** 后到者在边界停步。

### Requirement: E4 08 模块衔接 · 将局部结果交给执行方

E4 已知路线与现场通行 SHALL 将局部结果交给执行方。

#### Scenario: 尚未进入窄口

- **WHEN** 尚未进入窄口
- **THEN** 不能跳到另一端。

### Requirement: E4 09 写入与覆盖 · 通路检查不改写建筑

E4 已知路线与现场通行 SHALL 通路检查不改写建筑。

#### Scenario: 多次查询已损坏入口

- **WHEN** 多次查询已损坏入口
- **THEN** 损坏记录只有一次。

### Requirement: E4 10 修改影响 · 替换路线计算保持个人边界

E4 已知路线与现场通行 SHALL 替换路线计算保持个人边界。

#### Scenario: 更换等价实现重跑

- **WHEN** 更换等价实现重跑
- **THEN** 同一局结局和受阻时刻一致。
