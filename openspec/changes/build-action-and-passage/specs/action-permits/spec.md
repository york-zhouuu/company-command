## ADDED Requirements

### Requirement: D2 01 职责 · 互斥通路同刻只有一人获准

D2 行动许可与独占资源 SHALL 互斥通路同刻只有一人获准。

#### Scenario: 两人申请同一入口

- **WHEN** 两人申请同一入口
- **THEN** 后到者等待。

### Requirement: D2 02 管理对象 · 许可绑定人和尝试

D2 行动许可与独占资源 SHALL 许可绑定人和尝试。

#### Scenario: 同人改令后再次尝试

- **WHEN** 同人改令后再次尝试
- **THEN** 许可不得混用。

### Requirement: D2 03 输入与输出 · 依有效请求核对资源

D2 行动许可与独占资源 SHALL 依有效请求核对资源。

#### Scenario: 旧许可已经释放

- **WHEN** 旧许可已经释放
- **THEN** 新请求可获准。

### Requirement: D2 04 运行规则 · 允许已获准者持续通过

D2 行动许可与独占资源 SHALL 允许已获准者持续通过。

#### Scenario: 前人尚未离开

- **WHEN** 前人尚未离开
- **THEN** 后来者不能挤入。

### Requirement: D2 05 职责边界 · 不直接挪动角色

D2 行动许可与独占资源 SHALL 不直接挪动角色。

#### Scenario: 刚获许可

- **WHEN** 刚获许可
- **THEN** 仍在原地。

### Requirement: D2 06 异常情况 · 只按对应凭据释放

D2 行动许可与独占资源 SHALL 只按对应凭据释放。

#### Scenario: 前次迟到释放

- **WHEN** 前次迟到释放
- **THEN** 新许可保留。

### Requirement: D2 07 战斗验收 · 检验两人争用

D2 行动许可与独占资源 SHALL 检验两人争用。

#### Scenario: 两人都发现便道

- **WHEN** 两人都发现便道
- **THEN** 日志不出现重叠通行。

### Requirement: D2 08 模块衔接 · 向执行方返回可用性

D2 行动许可与独占资源 SHALL 向执行方返回可用性。

#### Scenario: 入口被占

- **WHEN** 入口被占
- **THEN** 执行等待不泄露身份。

### Requirement: D2 09 写入与覆盖 · 保留有效许可到停止或兑现

D2 行动许可与独占资源 SHALL 保留有效许可到停止或兑现。

#### Scenario: 占有人阵亡

- **WHEN** 占有人阵亡
- **THEN** 下一位能再申请。

### Requirement: D2 10 修改影响 · 恢复互斥关系

D2 行动许可与独占资源 SHALL 恢复互斥关系。

#### Scenario: 持有许可时保存

- **WHEN** 持有许可时保存
- **THEN** 恢复后不重复授予。
