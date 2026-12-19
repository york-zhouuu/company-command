## ADDED Requirements

### Requirement: D1 01 职责 · 校验指挥权与适用范围

D1 指令授权 SHALL 校验指挥权与适用范围。

#### Scenario: 未获授权调预备队

- **WHEN** 未获授权调预备队
- **THEN** 不能直接派人。

### Requirement: D1 02 管理对象 · 保留对分工权限的判断依据

D1 指令授权 SHALL 保留对分工权限的判断依据。

#### Scenario: 复核一份子任务

- **WHEN** 复核一份子任务
- **THEN** 能追到岗位与授权。

### Requirement: D1 03 输入与输出 · 核对提议者及目标

D1 指令授权 SHALL 核对提议者及目标。

#### Scenario: 一班长提出调未授权人员

- **WHEN** 一班长提出调未授权人员
- **THEN** 请求不产生分工。

### Requirement: D1 04 运行规则 · 送达与处理重新核权

D1 指令授权 SHALL 送达与处理重新核权。

#### Scenario: 旧任发出后失去岗位

- **WHEN** 旧任发出后失去岗位
- **THEN** 未生效派工不能沿用旧任权限。

### Requirement: D1 05 职责边界 · 不提前探查真实路况

D1 指令授权 SHALL 不提前探查真实路况。

#### Scenario: 通路实际封闭

- **WHEN** 通路实际封闭
- **THEN** 不据此拒绝增援令。

### Requirement: D1 06 异常情况 · 重复提交不能重复核发

D1 指令授权 SHALL 重复提交不能重复核发。

#### Scenario: 相同指令再次提交

- **WHEN** 相同指令再次提交
- **THEN** 只保留一次正式发布。

### Requirement: D1 07 战斗验收 · 区分越级下达和下属自主调人

D1 指令授权 SHALL 区分越级下达和下属自主调人。

#### Scenario: 同一无权岗位与连长分别下令

- **WHEN** 同一无权岗位与连长分别下令
- **THEN** 连长仍可直接下令。

### Requirement: D1 08 模块衔接 · 已生效行动经成员判断提交

D1 指令授权 SHALL 已生效行动经成员判断提交。

#### Scenario: 子任务刚到

- **WHEN** 子任务刚到
- **THEN** 不能替成员决定出发。

### Requirement: D1 09 写入与覆盖 · 只批准有效交接

D1 指令授权 SHALL 只批准有效交接。

#### Scenario: 任命目标不符

- **WHEN** 任命目标不符
- **THEN** 保持空缺。

### Requirement: D1 10 修改影响 · 后端替换仍需核权

D1 指令授权 SHALL 后端替换仍需核权。

#### Scenario: 适配器返回名单外成员

- **WHEN** 适配器返回名单外成员
- **THEN** 不得越权调动。
