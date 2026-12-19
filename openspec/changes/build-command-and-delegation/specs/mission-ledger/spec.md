## ADDED Requirements

### Requirement: D5 01 职责 · 管理未兑现的责任

D5 任务、分工与承诺 SHALL 管理未兑现的责任。

#### Scenario: 守桥令刚发布

- **WHEN** 守桥令刚发布
- **THEN** 保留责任与送达区别。

### Requirement: D5 02 管理对象 · 分开原话目标限制与版本

D5 任务、分工与承诺 SHALL 分开原话目标限制与版本。

#### Scenario: 查看增援分工

- **WHEN** 查看增援分工
- **THEN** 可追查上级任务。

### Requirement: D5 03 输入与输出 · 接收已核准发布与反馈

D5 任务、分工与承诺 SHALL 接收已核准发布与反馈。

#### Scenario: 到位未回报

- **WHEN** 到位未回报
- **THEN** 连长不能直接得知。

### Requirement: D5 04 运行规则 · 同一任务分别向个人生效

D5 任务、分工与承诺 SHALL 同一任务分别向个人生效。

#### Scenario: 改令只到一人

- **WHEN** 改令只到一人
- **THEN** 另一人保持旧依据。

### Requirement: D5 05 职责边界 · 任务登记不产生坐标变化

D5 任务、分工与承诺 SHALL 任务登记不产生坐标变化。

#### Scenario: 指令没有送达

- **WHEN** 指令没有送达
- **THEN** 援兵不移动。

### Requirement: D5 06 异常情况 · 旧回执不重启旧任务

D5 任务、分工与承诺 SHALL 旧回执不重启旧任务。

#### Scenario: 撤销后收到迟报

- **WHEN** 撤销后收到迟报
- **THEN** 当前职责不变。

### Requirement: D5 07 战斗验收 · 用正式分工检验派人结果

D5 任务、分工与承诺 SHALL 用正式分工检验派人结果。

#### Scenario: 方原选择一人支援

- **WHEN** 方原选择一人支援
- **THEN** 只给获选者新的任务。

### Requirement: D5 08 模块衔接 · 向继任者交接已生效责任

D5 任务、分工与承诺 SHALL 向继任者交接已生效责任。

#### Scenario: 前任在判断中阵亡

- **WHEN** 前任在判断中阵亡
- **THEN** 已处理的委派可以续办。

### Requirement: D5 09 写入与覆盖 · 只追加核准版本

D5 任务、分工与承诺 SHALL 只追加核准版本。

#### Scenario: 同一人已获分工

- **WHEN** 同一人已获分工
- **THEN** 复查不重复派给同一人。

### Requirement: D5 10 修改影响 · 恢复后不重发初始指令

D5 任务、分工与承诺 SHALL 恢复后不重发初始指令。

#### Scenario: 保存时分工还在途

- **WHEN** 保存时分工还在途
- **THEN** 送达最多一次。
