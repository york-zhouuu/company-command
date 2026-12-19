## ADDED Requirements

### Requirement: C3 01 职责 · 只在本人职责内提议

C3 成员判断与意图 SHALL 只在本人职责内提议。

#### Scenario: 陈越接令

- **WHEN** 陈越接令
- **THEN** 只能申请本人行动。

### Requirement: C3 02 管理对象 · 保留意图、提交依据与时刻

C3 成员判断与意图 SHALL 保留意图、提交依据与时刻。

#### Scenario: 延迟回令

- **WHEN** 延迟回令
- **THEN** 可追到原提示。

### Requirement: C3 03 输入与输出 · 使用个人材料和可尝试项

C3 成员判断与意图 SHALL 使用个人材料和可尝试项。

#### Scenario: 桥面损坏尚未察觉

- **WHEN** 桥面损坏尚未察觉
- **THEN** 决策看不到受损净宽。

### Requirement: C3 04 运行规则 · 允许等待和暂不回复

C3 成员判断与意图 SHALL 允许等待和暂不回复。

#### Scenario: 角色选择不动

- **WHEN** 角色选择不动
- **THEN** 无增援位移。

### Requirement: C3 05 职责边界 · 预案须复核适用范围

C3 成员判断与意图 SHALL 预案须复核适用范围。

#### Scenario: 命令附新限制

- **WHEN** 命令附新限制
- **THEN** 不能直接启动。

### Requirement: C3 06 异常情况 · 无效答复不得产生附加操作

C3 成员判断与意图 SHALL 无效答复不得产生附加操作。

#### Scenario: 后端给出未知动作

- **WHEN** 后端给出未知动作
- **THEN** 不代为猜测选项。

### Requirement: C3 07 战斗验收 · 对比快答和排队后的个人行动

C3 成员判断与意图 SHALL 对比快答和排队后的个人行动。

#### Scenario: 第 5 秒同时增援

- **WHEN** 第 5 秒同时增援
- **THEN** 记录出发及后续交火。

### Requirement: C3 08 模块衔接 · 返回后复查个人依据

C3 成员判断与意图 SHALL 返回后复查个人依据。

#### Scenario: 收到撤销才返回旧答复

- **WHEN** 收到撤销才返回旧答复
- **THEN** 不再按旧计划前进。

### Requirement: C3 09 写入与覆盖 · 记录意图但不写动作结果

C3 成员判断与意图 SHALL 记录意图但不写动作结果。

#### Scenario: 许可尚未兑现

- **WHEN** 许可尚未兑现
- **THEN** 不能宣布到岗。

### Requirement: C3 10 修改影响 · 允许策略与异步端互换

C3 成员判断与意图 SHALL 允许策略与异步端互换。

#### Scenario: 相同材料返回相同选择和延迟

- **WHEN** 相同材料返回相同选择和延迟
- **THEN** 结果及有效次序不变。
