## ADDED Requirements

### Requirement: C2 01 职责 · 分开个人和岗位

C2 身份与岗位任期 SHALL 分开个人和岗位。

#### Scenario: 任期结束

- **WHEN** 任期结束
- **THEN** 人物记录保留。

### Requirement: C2 02 管理对象 · 按稳定身份记录本局岗位履历

C2 身份与岗位任期 SHALL 按稳定身份记录本局岗位履历。

#### Scenario: 同名人员并存

- **WHEN** 同名人员并存
- **THEN** 以身份引用区分。

### Requirement: C2 03 输入与输出 · 只接受已确认的履职变化

C2 身份与岗位任期 SHALL 只接受已确认的履职变化。

#### Scenario: 方原仍在执行

- **WHEN** 方原仍在执行
- **THEN** 单纯无回音不等于撤职。

### Requirement: C2 04 运行规则 · 在实际阵亡后结束任期

C2 身份与岗位任期 SHALL 在实际阵亡后结束任期。

#### Scenario: 班长中弹阵亡

- **WHEN** 班长中弹阵亡
- **THEN** 旧权限失效。

### Requirement: C2 05 职责边界 · 禁止继承个人感知

C2 身份与岗位任期 SHALL 禁止继承个人感知。

#### Scenario: 接任者读取交接

- **WHEN** 接任者读取交接
- **THEN** 不含前任私人判断。

### Requirement: C2 06 异常情况 · 无接替人时保留空缺

C2 身份与岗位任期 SHALL 无接替人时保留空缺。

#### Scenario: 未配置有权副手

- **WHEN** 未配置有权副手
- **THEN** 不自动另选一人。

### Requirement: C2 07 战斗验收 · 比较同一伤亡下的接任

C2 身份与岗位任期 SHALL 比较同一伤亡下的接任。

#### Scenario: 只改变接替名单

- **WHEN** 只改变接替名单
- **THEN** 任期和后续命令随之变化。

### Requirement: C2 08 模块衔接 · 按授权与实际收件交接

C2 身份与岗位任期 SHALL 按授权与实际收件交接。

#### Scenario: 通知仍在途

- **WHEN** 通知仍在途
- **THEN** 不产生接替者分工。

### Requirement: C2 09 写入与覆盖 · 拒绝迟到的旧任命

C2 身份与岗位任期 SHALL 拒绝迟到的旧任命。

#### Scenario: 同一通知被重放

- **WHEN** 同一通知被重放
- **THEN** 不重复开启任期。

### Requirement: C2 10 修改影响 · 读档恢复在途交接

C2 身份与岗位任期 SHALL 读档恢复在途交接。

#### Scenario: 岗位空缺中存档

- **WHEN** 岗位空缺中存档
- **THEN** 与原局相同责任和交接结果。
