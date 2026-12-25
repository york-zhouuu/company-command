# 游戏客户端

[G6 的发行目录与本机偏好](../resources/客户端目录.md)在应用期持有，E1 和 G6 的局内授权按每个实例独立释放。

## X2 选择与恢复

[Records](../persistence/records.gd) 的 page 与 legacy_page 分开列举。选中后由 X4 保留来源，旧档按原文件及摘要读取，同名新槽不会替代旧文件。接纳后由 Archive.pin 持有。target 固定空槽或指定的旧记录，Session.save 在共同点发布，旧档只另存新槽。路径仅在原兼容入口由 X2 解释。recovery 在损失确认的两端按同一原件查可读时点，变化须重选，不保证未来依赖可用。撤销详情以原点标记为准，未明确时禁止继续查阅。

Preparation.page 仅在 select 成功的管理期列本父键已发布的修订，采用由 Campaign.pin 重查批次。首点发布未明只查首点，禁止重新登记。现行第四版快照和原迁移来源不变。

## G1 输入和 G2 设备 v1

[主画面](scenes.gd)持有唯一帧、应用通知、当前及候选面板。macOS 通过系统自带 osascript 的固定 AppKit 观察程序只收取就绪、休眠和唤醒。进程随主画面退出，程序不含用户输入。无法建立休眠通知时菜单仍可用，暂停运行并说明原因。Godot 应用失焦默认停止，需要手动继续。系统账户由应用进程与 user:// 决定，换账户启动时重新读取偏好，外送授权没有本机持久副本。

页面取得 G2 mounted 的实际区域后，由 G1 enter 分配当前焦点域，register 登记动作、回调、撤销、是否连续及同域键位。无效返回空 Callable。控件按返回值交单个字典，文本框在 text_changed 提交编辑文本，回车确认由控件单独办理。point、drag、touch 交逻辑像素，zoom 交缩放变化。连续操作共享 ticket，begin/change/end 或撤销。单次回调返回状态，pending 或 accepted 通过 answer 回原 ticket，失效不补发。release 解除原登记，换任、换页和撤场用 enter 收回焦点域。撤销操作不改变已成业务事实。

X4 按 Product.CLIENT_NEEDS 与 Assembly 原规则配对，Session.device 仅按原运行和用途办理。G1 接 H1d 与受限外送用途，G2 只读 H1d 与 G6.scene。X3.essential 复用必要租用判断，历史不查。无任何设备分片。draw_opportunity 只给获选画面内的绘制时机，withdrawn 收回该代，B4、A4、F 系列表现与 X2 播放器须分别取得内容与实际呈现许可。

## 正式入口与 X4 的实际采用

[main.tscn](main.tscn) → [系统菜单](main.gd) → [Desk](../runtime/desk.gd) → [Battle](../runtime/battle.gd)。主场景与自动加载各一份。没有发行关卡时仍能进入界面。归属为当前系统用户。加载、暂停、只读历史和结清各自只显示合法操作。设备帧先处理暂停，再在旧局停表的前提下准备并确认候选，或按现局运行时序交 X1。未明初始点只查。G6 失效遮蔽并重新挂接同局。必要模型失去时手动继续会再核，无自动派发。

X4.page 绑定页面和原运行。调用以操作名和字典提交。records 返回本页选择引用和可区分来源。scenario 按固定发行引用与模式、所选父点建立无局准备范围，plans 取本页修订，sheet 查原授权视图，use_sheet 明确采用。仅已挂接的 A2 管理页（Product.MANAGEMENT_PAGE 规定 res://client/personnel.gd）可用 Battle.management_page 取得本次 plans、sheet 与 edit_plan。换页、撤场、改选或重绑撤权。系统菜单无编辑权。A2 的 edit_plan 在此范围内交 ref、明确批次 batch 和 requests。无 ref 用本批次新建分支，原引用续写原分支，D1、C2、X2 原入口裁决与发布。返回新引用或原方拒绝。失权、换选和建候选清除资格。管理编辑页面未接，不授予 G1 或关卡原始档案。

选定后 X4 提示损失和用途，confirm 以原 ticket 复核，当次进入 begin 系列。持有同一授权的可信程序可随确认交 synchronous 请求同步取得。现局运行先需分批，未确认不能借旧入口越过提示。取消和失败留在原暂停。退出与保存后退出各自确认，正常结束及放弃以 D4 选项和原令牌办结，未知只查原件。只读历史的战报和上一场失踪消息分开显示，撤回详情不撤战报。

本目录不提供正式战役内容、战术地图、命令编辑、人员管理页、战斗镜头或逐时回放。这些页面各自采用上述接口。B4 须先补暂停时已知地点的拟稿交接和受限回执。
