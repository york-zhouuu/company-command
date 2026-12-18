# 角色运行时替换记录

## 切换前

- 恢复点在 `Frontline/build/before-character-runtime/`。source 是用 git ls-files -co --exclude-standard 复制的原工作树文件，含未跟踪的有效文件。另存 openspec、原变更状态、引擎与游戏提交、引擎可执行文件及旧权重摘要。Godot 4.7.2 对应 ed1daf0bf，Frontline 基准 65905b74。实际权重和引擎沿用本地安装。
- 隔离副本使用独立用户目录。before_read.gd 从原样本创建并重新打开人物档案 P-000128，查得版本 17。在副本重放 clock.flr，第 2731 步结束，45/45 个指纹相符。见 dossier.log 和 reopen.log。
- 恢复时从 source 另复制到空目录，排除验证用 before_read.gd 与 .godot 导入缓存，使用匹配的引擎重新导入，在隔离目录验证原始记录。不能覆盖当前工作树或用户档案。此副本未备份个人存档。
- [旧入口与退出条件](migration.md)按生成、收件、候选、行动与结算列明。原钟楼 attack-10-model.json 中本人反应与岗位依据分离，更新先于上一决定的生效。车站按实体位置分派、登记演练把核实处理为延时转发，均列为旧实现反例。原数据只用于回归。

## 兼容边界

旧档案 PERSONNEL-1 通过 Archive 按原格式读取。旧录像按原 header.settings 与 company_initial 恢复旧路径。新运行时必须在开局标记版本，决策按请求和稳定行动 ID 关联。新协议的候选选择不能被旧的 A 到 H 字母适配器截断。网络、任意时点存档与真实模型需要独立验收。
