## Why

双桥的两个预备队员常在同一时刻读到命令。当前每个请求立即开始，真实后端只有一个空位时，第二人将更晚动身。如果不区分排队、思考和恢复，连长会被错误的时机误导。

## What Changes

- 把个人意图、提交与复查从即时策略调用中独立出来，保留自愿等待、组合行动与事前授权。
- 让慢任务显式排队，支持优先级、并发额度、失效、取消、后端失败与隔离回调。暂停冻结可交付进度。
- 双桥交火中比较不同算力下的出发、射击、伤亡与任务状态。提供异步接入示例，不加载模型。

## Capabilities

### New Capabilities

- `member-deliberation` · C3 成员判断与意图
- `inference-scheduling` · X3 推理与算力调度

### Modified Capabilities

沿用现有主规格，新增职责单列。

## Impact

改 [个人判断](../../../game/bridges/decisions.gd)、[角色](../../../game/bridges/roles.gd)、[装配](../../../game/assembly.gd)、复盘及存档。沿用 X1 的有效时刻。保留本地策略作为对照，模型评测、云端接入、完整心理与伤情另验。
