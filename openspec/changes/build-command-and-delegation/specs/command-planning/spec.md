## ADDED Requirements

### Requirement: C1 01 职责 · 允许受托岗位自主分工

C1 指挥计划与复查 SHALL 允许受托岗位自主分工。

#### Scenario: 上级只给目标与授权

- **WHEN** 上级只给目标与授权
- **THEN** 由岗位本人选人或暂缓。

### Requirement: C1 02 管理对象 · 保留计划期限和当前依据

C1 指挥计划与复查 SHALL 保留计划期限和当前依据。

#### Scenario: 明确承诺复查

- **WHEN** 明确承诺复查
- **THEN** 时刻可随档恢复。

### Requirement: C1 03 输入与输出 · 只收已处理的岗位责任

C1 指挥计划与复查 SHALL 只收已处理的岗位责任。

#### Scenario: 收到提示尚未读

- **WHEN** 收到提示尚未读
- **THEN** 不能派工。

### Requirement: C1 04 运行规则 · 允许按期限再判断

C1 指挥计划与复查 SHALL 允许按期限再判断。

#### Scenario: 援军没有回音

- **WHEN** 援军没有回音
- **THEN** 到期可再考虑。

### Requirement: C1 05 职责边界 · 不把决定当作执行

C1 指挥计划与复查 SHALL 不把决定当作执行。

#### Scenario: 方原刚提出派人

- **WHEN** 方原刚提出派人
- **THEN** 预备队还未动身。

### Requirement: C1 06 异常情况 · 失去岗位不能采纳迟答

C1 指挥计划与复查 SHALL 失去岗位不能采纳迟答。

#### Scenario: 原班长阵亡后才答

- **WHEN** 原班长阵亡后才答
- **THEN** 不发新令。

### Requirement: C1 07 战斗验收 · 比较授权对增援影响

C1 指挥计划与复查 SHALL 比较授权对增援影响。

#### Scenario: 同一敌情改变可调名单

- **WHEN** 同一敌情改变可调名单
- **THEN** 有权可派无权可请示。

### Requirement: C1 08 模块衔接 · 通过个人判断入口申请算力

C1 指挥计划与复查 SHALL 通过个人判断入口申请算力。

#### Scenario: 指挥思考期间交火

- **WHEN** 指挥思考期间交火
- **THEN** 个人仍能受伤或射击。

### Requirement: C1 09 写入与覆盖 · 不覆盖已发布责任

C1 指挥计划与复查 SHALL 不覆盖已发布责任。

#### Scenario: 班长选择等待

- **WHEN** 班长选择等待
- **THEN** 原任务保留。

### Requirement: C1 10 修改影响 · 恢复进行中的判断

C1 指挥计划与复查 SHALL 恢复进行中的判断。

#### Scenario: 暂停重开

- **WHEN** 暂停重开
- **THEN** 不重复发起同次复查。
