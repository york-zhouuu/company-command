## ADDED Requirements

### Requirement: E3 01 职责 · 按有效时间推进动作

E3 持续动作与中断 SHALL 按有效时间推进动作。

#### Scenario: 选择搜索

- **WHEN** 选择搜索
- **THEN** 现场结果延后产生。

### Requirement: E3 02 管理对象 · 保留路线阶段和剩余工作

E3 持续动作与中断 SHALL 保留路线阶段和剩余工作。

#### Scenario: 中途暂停

- **WHEN** 中途暂停
- **THEN** 有效进度冻结。

### Requirement: E3 03 输入与输出 · 提交实际位移提议

E3 持续动作与中断 SHALL 提交实际位移提议。

#### Scenario: 负伤后仍能移动

- **WHEN** 负伤后仍能移动
- **THEN** 使用现场步速。

### Requirement: E3 04 运行规则 · 中断保留已实现的位移

E3 持续动作与中断 SHALL 中断保留已实现的位移。

#### Scenario: 撤销到达

- **WHEN** 撤销到达
- **THEN** 停止后不瞬移。

### Requirement: E3 05 职责边界 · 由世界确认效果

E3 持续动作与中断 SHALL 由世界确认效果。

#### Scenario: 尚未到达岗位

- **WHEN** 尚未到达岗位
- **THEN** 不能返回到位。

### Requirement: E3 06 异常情况 · 失能清理未完成动作

E3 持续动作与中断 SHALL 失能清理未完成动作。

#### Scenario: 途中阵亡

- **WHEN** 途中阵亡
- **THEN** 没有后续移动。

### Requirement: E3 07 战斗验收 · 让绕行代价影响增援

E3 持续动作与中断 SHALL 让绕行代价影响增援。

#### Scenario: 完好与损坏路面对照

- **WHEN** 完好与损坏路面对照
- **THEN** 起步相同而到位有差异。

### Requirement: E3 08 模块衔接 · 将局部受阻反馈交还当事人

E3 持续动作与中断 SHALL 将局部受阻反馈交还当事人。

#### Scenario: 首次尝试失败

- **WHEN** 首次尝试失败
- **THEN** 本人才能据此再选。

### Requirement: E3 09 写入与覆盖 · 不覆盖新版动作

E3 持续动作与中断 SHALL 不覆盖新版动作。

#### Scenario: 旧绕行决定迟到

- **WHEN** 旧绕行决定迟到
- **THEN** 新目的地不变。

### Requirement: E3 10 修改影响 · 按进行中的动作恢复

E3 持续动作与中断 SHALL 按进行中的动作恢复。

#### Scenario: 踏查中读档

- **WHEN** 踏查中读档
- **THEN** 不丢失时间也不重复发起。
