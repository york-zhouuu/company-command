# 单场建筑与结构变化

## H1 从地块到现场

[生成与分批搜索](generator.gd) · [布局约束](partition.gd) · [楼层与实体](blueprint.gd) · [原件查询](origin.gd) · [建局与战役](../structures/site.gd) · [声明](../world/schema.gd)

**X4**　沿用 Battle.open。分批准备可选择 begin_open，保存其 id，按候选组合数调用 continue_open 或按 id 取消 cancel_open。preparing 仍可继续。首次成功才替换当前局。重送已撤销、已完成或已替换的代次返回 obsolete。不可由内容提供 entities.H1 或 entities.H2。无建筑可省略 sites。场景和建筑包均为普通数据，米制、Y 向上、模拟微秒、质量千克。

**输入**　modules.E1.sites 含 terrain 地表版本、seed、plots 地块字典及可选 bindings。每个地块有独立键、group、origin、grade、bounds 和可选 exclude，分别为联合组、世界基准点、地表高程、地块包围盒和禁建盒。plans 引用楼型，mode 默认 fixed，另有 constrained 与 generated。固定只允许确定选择。按斜线键路径设置 locks，preference 按楼型排序。required 中每条 from 默认 outside，to 用层名/room/房名，width、height、step 定净空与允许阶差，immediate 要求已打开。相邻地块的共墙必须同组且同方向共格，跨楼可用独立连廊地块连接两侧。G1 的交互与 F1 地形制作在各自模块接续。

**G6**　modules.G6.buildings 的 version 为 1，revision 指向冻结建筑包。cell 为局部体素边长，block 为块边格数，precision 为接缝误差，sample 为踏面采样上限，mass_step 为承重计算的质量刻度。materials 每项包含 density、bearing、bond、stiffness、span、overhang、medium 和可选的曲线 curve。承载及接合强度按单位面积可承载的质量设置。medium 必须存在于同版本 sensory.materials。members 每项含厚度方向 axis、按 share 合计一的 layers，各层给 material，可选 thickness。可限定 sizes 和安装型号 socket。几何片和感官介质在 E2 同一版本，历史读取无需取现局资源替换。

**楼型**　plans 每项用 x、z 两组开间尺寸、wall 墙厚、slab 板厚、base 地面偏移及 levels 从下到上定义。层含 id、height 和按 z 行 x 列排列的 rooms。每格填房名、空字符串室外或允许房名数组。uses 按房名给用途。requirements 按房名给 min_area、max_area、adjacent。连通性、共享边和必要入口由 H1 生成。楼层 voids、sky 用 列/行 键分别留出板洞和天井。低于地面可用负 base。profiles 将各构件用途映射到 G6 型号。

**边界和竖向**　openings 以 层/列/行/x 或 z 定位沿对应正轴延伸的边。可给一项或一组可选项，空值代表实墙。left、sill、width、height、frame 控制洞口和框，leaf 指定独立面板或玻璃的型号，open、operable、pose、directions、methods、handle、capacity 限制姿态和操作。flights 按 id、slot 上层井格、from/to 两侧空间、start/end、count、width 和 ramp 定义梯段。members 以 id、role、box、可选 frame、axis、walk、sides、foundation、load 表达独立梁柱、平台和栏杆。cuts 按构件键提供局部初损盒。places 给 host、point 以及是否 mount，bindings 按 owner、id、place 绑定真实来源。

**受限查询**　安装方为 D2、E3 签发 building_contact，按部件、侧别、世界接触点和当前截面取通道引用，返回无匹配、歧义或过期。H2 获得本次相关原件的查询闭包。original 给不变材料，intersect 接受 point 或 a、b 或 region 与可选凸体 planes，material_window 以局部 AABB 取层片和只读边缘，connections 与 support_region 给直接连接与相关承重闭合区。当前残余与实际负担必须从 E2 取得。沿共面相接才传力，地基路径、截面和余量由 [Frame](frame.gd) 与 [Balance](balance.gd) 共同计算。几何按正交开间生成，转动件使用局部刚体变换。承重接触按包围区和材料截面近似，不能据此作工程预测。

**单场建世**　新战斗只采用关卡的空间与建筑定义。H1 不读写战役地点。原战斗恢复使用同一份生成原件、地形与材料版本，缺证退回原局。

## H2 建筑破坏

[结构演变](destruction.gd) · [取材和切割](fracture.gd) · [支承分配](stability.gd) · [碎块运动](dynamics.gd) · [结果投递](consequences.gd) · [E2 同组确认](../world/physical_cut.gd) · [G3 测量](../spatial/structure_sweep.gd)

H1 声明版本 4，H2 声明版本 3。引擎在有建筑的正式建局中登记物理计算，空地不启动结构演变。X4 收齐同一时刻的工作，E2 在已有提议通过权限和运动条件后按受影响部件展开范围，合并承载根、接触和原件。H2 给出变化，E2 整组确认后才切换 G3、发送结果并更新后续工作。没有 Agent 决策也会按模拟时间继续。计算缺失会阻止越过该边界，具体原因进入对局的 settlement_fault。新局准备失败不切走当前局。

### 建筑包与内容

[材料包](../resources/building_kit.gd)再要求 gravity、rest_speed、energy_step，单位依次为米每秒平方、米每秒和游戏作用量刻度。材料增加每立方米吸收量 work、按超载比例累计的 failure_seconds、立即失效比 failure_ratio（大于一）和非负摩擦系数 friction。损伤和承载曲线按发布的资源版本保存，调整已有规则要改变 revision。构件厚度方向 axis 决定分层和贯通的投影，承重方向由构件本身给出。破口可指定 breach_methods、directions、capacity。省略动作与方向限制时仍须经 G3 净空、E4 路段与 E3 实际执行。

材料可按 strain、cut、break、travel、impact、settle 在 signals 内分别提供 sound、light、vibration 的 radius 和 data。实际削弱、切除或运动产生对应分段。未配置则不产生对应的先兆。倒塌时刻不会被写入刺激。残余形状与材质保存在同一实体版本中，B2 仍须按事发范围采样。

### 从作用到确认

1. 已取得世界贡献权限的物理生产方可随同实际作用调用 `act_on(target, action)`。H3 在车辆接触具备已确认来源后使用 [material.submit](../action/structural_contact.gd) 投递后续作用。参数为本方效果引用、实际来源实体、来源内唯一份额名、目标构件、作用、模拟微秒和可选更正键。同份额重投取得已有结果，参数改变返回冲突。已发布更正作为新记录生效。X4 切换后旧入口失效。不得用选择、预留、上下文或模型文字充当已到达的作用。
2. 用世界坐标 a、b、可选 radius 和 work 表示定向作用。region 为世界 AABB 的分布作用只消耗分给本区域的 work。已松脱残骸可接受实际接触 point 和 impulse。生产方对进入各构件的份额负责。material.receipt 以提交返回的 id 读取处理状态及 physical.remaining，逐份给出已处理层段、消耗、散失和定向作用出口。余量由该来源继续处理，禁止重复扣减。具体武器的命中、弹道及再次传播由武器方接入。
3. E4 使用真实接触样本，E2 按承载根和挂接关系归集质量。库存按 mobility.stock_mass 与 stock 计算，所有实际负担须有 mass。已压上去和已成功取得支承分别记录。出现独立失效或接触压塌时保留已达位置，取消最终入座等依赖成功的结果。动作方接收中断与限制，失去挂点、碰撞和埋压经 E2 inbox 投给实际负责方。受领方以原 subject 和消息 id 提交 acknowledge，受领前由 E2 保留。H4、H3、E5 分别负责伤亡、车损、设备功能。
4. 结构与表面的版本改变经 E2 交 D3/D4 作为指定对象的目标依据。B4 接入时须注册批准函数，按运行实例、有效期、实体、已知发布序号和精度取获准材料。只在 surface 精度交形状和位置。A4、F5 应通过 B4 取得。战后或只读历史中可调用 Battle.structure_history(seq, ids)，取指定时刻的形状、运动与作用来源。历史不重算，不写回个人认识。

### 地点与演变

恢复双向核对 E2 的在场运动件与 H2 的运动段。当前时刻的姿态、速度与进度必须相符。

**持续失稳。** [H2](destruction.gd) 为每个失稳部件保留磨损速率与生效微秒。按剩余磨损除以速率向上取整到微秒，最短一微秒。最早的期限截住 X4 本次推进。局部负担、支承或接触作用改变时，先按旧速率累计到事发时刻，再求新的承载和期限。开始失稳时按材料发出一次 `strain`。无关发布不重复发声。仅刷新脚下采样且负担与分配未变时，保留原失稳起点。G3 复用静止物的已确认接触，同时按当次挂接和库存求质量。

包围盒相交或来自同一原件只能扩大查询范围。H2 先判明是否切到材料、冲量是否作用于实物、碰撞是否真的传力。实际受力、负担变化、支承解除和到期部件沿断裂前的接合面和共同载荷确定结算范围，先累计旧磨损，再分裂和重分配。未命中的作用仍回交穿越结果。同源但已分离且无受力联系的碎块保留自己的计时。

运动构件按自身的材料精度、速度和接地时刻确定短运动段。G3 扫掠和 E2 中间位置沿同一段取样。段中无关事件不重定支点和速度，不新增结构修订或声响。实际碰撞、切割、冲量和自身期限可开始新段。运动声响按开始和物理段端点产生，撞击、落定优先。

保存每个运动件的起止时刻、姿态、速度和接地依据，保留失稳起点与持续压迫的接触依据。无法追溯时退回原局。

同局保存保留 E2 完整历史、在途工作、接触负担、临界进度与运动。下一场不会恢复旧压力、载荷、空中构件和声音。

### 精度和范围

这是游戏内的近似物理。局部切口采用建筑包的 cell 和分层切片，裂隙按面相连。承载按截面、实际接合面和相对刚度计算。动态接触采用 G3 凸体测量，承重分配使用接触采样或包围区估算接触面积。定向运动以误差范围内的分段变换推进。建筑原点下的地基层按内容中的 base 和 slab 确定，地表物体仍参与 G3 接触。材料参数与地块均须由内容提供。

## P4 持续接触

[压力分担](pressure.gd)用同一构件的全部有效支点分担载荷，保留构件、对象、接触点、方向、原起点和负担。静止无变化时只保留持续条件。重分担或解除时以原起点和当前时刻封闭旧段。落地撞击仍由 [Dynamics](dynamics.gd) 分开给出。P4 交接第 2 版，H2 保存格式 5。无有效持续接触的旧记录可沿用，缺原时段的压力不得补猜。[H4](../health/README.md)按人消费。

### 外场持续受热（H5 · P09f）

G3 按 H1 原格和 E2 当前实材给仍能接触到热源的面格。[受热段](thermal.gd)以原构件、阶段效果和局部格记实际速率、起点。每格合计多个热源，每个热源只算一次。最早增加一个 `energy_step` 或耗尽该格剩余抵抗时，按已有 H2 时限截住时间。热输入改变、真实接触或实际负担变化也会结清相关尾量。格界统一用 [Solid.grid_box](solids.gd) 求出，H1 原件、G3 和 H2 使用相邻地址的共同界面。只刷新脚印不结量。

[物理裁决](destruction.gd)在原接合和新旧共同载荷范围内先结旧段，再把余量交给[切割](fracture.gd)。破口、脱落、承载失效、压力和可感线索走原流程。同点按新实材重新取得接触资格，旧面不会随碎块转移。分裂只保留仍有实材的原接触点和实际主材。已结热段只携带来源与当次物理引用等待同刻交接，既不计热，也不能从暂停片复活。工作片格式 5 含未结热段。[P11c](../../openspec/changes/archive/2026-12-24-define-projectile-and-effect-propagation/detailed-design.md#p11c-材料受热的同点依据) 通过 E2.heat v1 对同一截面的原场段、起点、局部材料和实际结清。旧 1–4 仅在从未有热场时转换。

[P11e 终局余热](../../openspec/changes/archive/2026-12-24-define-projectile-and-effect-propagation/detailed-design.md#p11e-终局地点的局部热尾量) 由 H2 在结束前依据同点原段、原件和实际受热部位计算。已到失效期限先完成物理结算。缺证退 X4。原片不变。

`Battle.closing_material_history()` 仅在结清后的授权历史中读取，给出原序号、时刻、热源、局部剂量和材料变化。恢复该历史用原局冻结点重建，不把结果写到下一场。


### U1 交接与卸载

E2 确认人员、车辆和挂接物退出时，[同一实际支承](../world/physical_cut.gd)按移除后的负担重算 H2。已造成的损伤保留。卸载不能给已离场主体追加新的现场压力。恢复由 [H2](destruction.gd) 依最后一次物理原件核载荷根及成员仍在场，不能让已经卸下的重量重新生效。见[实际离场](../world/README.md#u1-实际离场)。
