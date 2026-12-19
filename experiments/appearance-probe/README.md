# 整栋民房 · 从白模生成外观

[白模、模型原图与游戏实景](整栋民房.html)　·　[本机三维试玩](启动整栋民房.command)　·　[输入、性能与复测](整栋民房说明.md)

同一栋完好民房，比较单写居住历史和明确指定外观。试玩用本地 4B 生成的正反面缓存，按 1 至 6 对照，按 V 换机位，按 B 进入守楼演练。上一轮损伤试验保留在下方。

## 临街民房 · 四组材质对照

[交互对照](临街民房.html)　·　[四阶段总览](views/street/overview.jpg)　·　[本地三维试玩](启动临街民房.command)　·　[计时、战斗和复测](临街民房说明.md)

看同一栋楼从完好到炮击、火灾、降雨的过程。切换 34 米、62 米、16 米三档镜头，对比白模、基础材质、SDXS 局部细节与区域重绘。试玩使用已生成的贴图，复测会实际执行本地推理。

## 07 号墙 · 连续炮击与局部贴图

**当前实验**　[点选炮击位置](启动连续炮击.command)　·　[逐炮看白模、基础损伤和 SDXS](连续炮击.html)　·　[结构、缓存、交火与实测说明](连续炮击说明.md)

**[07 号墙渲染分工](07号墙渲染分工.md)**　预先准备完好墙的材质。程序决定破口和基础损伤，开火时让 SDXS 补充局部明暗和颗粒。Godot 在确认命中后显示变化，随后复用贴图逐帧绘制。

左键点砖面连续开火。每次命中改变白模，早到的生成结果在命中时才显示。空格看白模，按 B 进守墙演练。当前入口只加载 SDXS，旧版预设和 4B 入口仍可单独运行。

## 之前的预设墙体和模型对照

**本地 4B 实验**　[画面对照与帧间隔](4B实测.html)　·　[启动 4B](启动4B动态墙体.command)　·　[玩法和复测说明](4B说明.md)

下面是写实日光基线。选择「4B 贴图」能查看已有结果，按 G 在本机后台重新生成。

[拖动对照](墙体对照.html)　·　[白模和写实版](views/daylight.jpg)　·　[透视近景](views/perspective.jpg)　·　[三维实验](启动墙体实验.command)　·　[交火实录](views/defense.json)

双击 `启动墙体实验.command`。默认打开坦克破口的写实日光版，使用本机 Godot 和随项目提供的贴图。无需下载权重。

| 操作 | 结果 |
| --- | --- |
| 1 到 4 | 完好、步兵射击、坦克炮击、航弹爆炸 |
| 空格、Tab | 分别在白模与写实版、原版与写实版间切换。上方还可选基础贴图 |
| 左拖、右拖、滚轮 | 旋转、平移、缩放 |
| V、R | 切换透视、恢复初始正交视角 |
| B | 进入守墙演练或返回观察。离开演练时暂停交火，换墙体会重置演练 |

## 哪些改动让它更像实物

原有白模、破口形状、正交相机和[原版截图](views/comparison.jpg)保留。新层用砖面、混凝土断面和砾石地面的颜色、法线、环境遮蔽及粗糙度贴图表现侧光。编号和旧漆按墙面坐标磨损，破口的熏黑和剥落混合已有的 SDXS 采样。新碎砖由固定种子生成，按高度分布放置，提供接触阴影。它们只影响显示。墙体背面复用正面纹理，近看断面仍能见到网格分段。碎片没有逐块做刚体碰撞。

写实日光基线沿用三张 SDXS 原始输出，运行时加载事先准备好的贴图。新加的 4B 层可使用这套基线作为输入，按需提交生成。

[Poly Haven 资产许可为 CC0](https://polyhaven.com/license)。砖墙来自 Jan Burghardt 的 [Brick Wall 006](https://polyhaven.com/a/brick_wall_006)，断口和碎砖采用 Charlotte Baglioni 的 [Gravel Concrete 03](https://polyhaven.com/a/gravel_concrete_03)，地面来自 Rob Tuytel 的 [Gravel Ground 01](https://polyhaven.com/a/gravel_ground_01)。[源文件清单](wall/data/daylight/maps.json)包含下载地址、长度和校验值。

## 同一堵墙的交火对照

按 3 选坦克破口，按 B。敌甲、乙、丙从左侧绕墙争取在 18 秒内越过黄线，敌丁从墙后掩护。我方林、周负责阻击，陈是唯一预备队。点「原位警戒」开战，局后点「重新部署」再选「增援左翼」。战斗中也能改令，右侧可向上滚动查阅逐次伤亡。演练为裁判视角，作战双方依据射程和墙体遮挡选择最近目标。

| 初始墙体 | 原位警戒，阵亡人数按我方 / 敌方排列 | 开场增援左翼，阵亡人数按我方 / 敌方排列 |
| --- | --- | --- |
| 完好 | 2 / 3，守住 | 1 / 3，守住 |
| 步兵弹坑 | 2 / 3，守住 | 1 / 3，守住 |
| 坦克破口 | 3 / 2，失守 | 1 / 3，守住 |
| 航弹缺口 | 3 / 2，失守 | 2 / 3，守住 |

坦克破口原位警戒时，敌丁在[第 1.5 秒](views/exchange.jpg)隔墙击伤陈。陈的行动和后续射速受影响。5.6 秒陈击毙敌丁，7.9 秒重伤的陈被敌丙击毙，场上已无人阻击，12.6 秒[敌乙越线](views/result_watch.jpg)。开场调陈增援，他离开中线并参与左翼交火，周在 7.3 秒击毙敌丙，[守住防线](views/result_reinforce.jpg)。改成完整墙时，敌丁开局没有这条射线。

每 0.1 秒结算一次行动和交火。射线在固定高度 1.52 米穿过墙厚范围，检查建模时剔除悬空部分后的占用格。各伤亡由命中扣减体力产生，同一时刻的射击一起结算。初始墙损是四个独立的演示预设，本轮交火不继续凿墙。此实验未接入主游戏。每种墙体和命令都遍历四种画风，核对墙网格对象和整个伤亡过程，再导出不重复的八局记录。

## 转动镜头的开销

[本机记录](views/timing.json)使用 Apple M5 Pro、Godot 4.7.2、Metal Forward+，实际视口 1139 × 730。关闭帧率上限与垂直同步，在同一坦克破口上按原版、写实、写实、原版的顺序测量。每轮预热 50 帧，再以同一路径转动相机 240 帧。写实版两轮帧间隔中位数为 11.95 和 12.88 毫秒，P95 为 15.89 和 15.42 毫秒。原版中位数为 10.29 和 13.10 毫秒。帧间隔包含引擎与显示调度，不能当作纯 GPU 计时。这些结果不包含首次建模、加载、图像推理或全场作战，无法据此推断整场游戏的资源节省。

## 写实版复跑

```sh
.venv/bin/python daylight_maps.py
./启动墙体实验.command --resolution 1200x730 --audio-driver Dummy -- --sun
./启动墙体实验.command --headless --script res://overview.gd
./启动墙体实验.command --resolution 1200x730 --audio-driver Dummy -- --verify
./启动墙体实验.command --resolution 1200x730 --audio-driver Dummy --disable-vsync -- --timing
.venv/bin/python verify.py
```

## 原版贴图实验

- 同一面原始砖墙、左上角编号和墙脚色带均由程序构造。三种损伤从完好墙面独立开始。15 个局部凹坑、中部穿孔、从墙冠塌到地面的缺口分别来自预设的深度和缺失范围。Godot 依此建网格，去掉与墙脚不连通的残片。碎砖是静态布景。这些造型只用于检验表达，不预测现实毁伤，也未接入正式游戏的物理、通行和视线判断。
- 每个场景的 [输入示例](wall/data/tank_input.png) 是程序生成的 512 × 512 局部引导图，包含墙面和缺损。SDXS-512 DreamShaper 用文本和弱图像引导生成一张图。实现将 TAESD 编码结果以 0.12 系数混入种子 912 的噪声，单步去噪后解码。该系数没有物理含义，模型没有为局部修补专门训练。
- [第一轮输出](wall/data/direct/tank_raw.png) 出现了额外门窗、台阶。第二轮保留输入和种子，描述改为更小尺度的颗粒或烟灰。[第二轮输出](wall/data/tank_raw.png) 仍可能出现无关形状。合成只提取局部亮暗和纹理强度，影响剥落区的颜色和烟灰分布。轮廓、裂纹路径和遮罩由程序生成。模型没有修改网格或游戏状态。允许区域以外的最终贴图与原始贴图逐像素一致。检查针对未压缩的纹理像素，遮罩内包括最后被网格删除的部分。
- 三种视图共用同一网格。白模和最终图的差异包括原墙贴图、程序破坏和模型纹理三项。判断模型贡献应比较程序贴图和叠加 SDXS 的结果。背面复用正面 UV，断口和碎砖使用简化材质。此场景没有验证跨视角生成、实时逐帧生成、长期存档或多个模型一起运行的性能。

### 原版模型的本机实测

Apple M5 Pro，48 GiB，Godot 4.7.2 Forward+ / Metal，PyTorch MPS，FP16。SDXS 图像主干 315,746,244 个参数，CLIP 123,060,480，TAESD 2,445,063。三者合计约 4.41 亿。模型文件固定版本见 [weights.json](weights.json)，[上游模型卡](https://huggingface.co/IDKiro/sdxs-512-dreamshaper) 标注 OpenRAIL++。本地权重和两个 Python 环境都已被 Git 忽略。

[独立推理计时](samples/sdxs/report.json) 逐次生成 512 × 512 贴图，计入文本编码、图像编码、生成、解码和结果回读。该轮首张约 6.99 秒，后续 20 张中位 67.77 毫秒，P95 为 73.82 毫秒。预热与首次编译影响很大。每次结束时采样的 MPS 驱动分配量最高约 1.27 GB，不代表整机内存峰值。[墙体三次计时](wall/data/wall.json) 还包括构造和写出输入图，不包括之后的合成、Godot 渲染、角色决策和磁盘读取权重。

[另一个实验](samples/vlm.json) 使用本地 MLX 版 Qwen3.5 2B 4bit 看砖墙和钢板，返回参数，由程序画出污迹。[第一轮](samples/vlm_free.json) 在烟熏和雨后给出相同参数。补充数值范围后仍有越界颜色。这些输出只供诊断，未参与 07 号墙。

### 原版复跑

在本目录运行。本机看结果无须重新安装模型。

```sh
.venv/bin/python fetch.py
.venv/bin/python verify.py
.venv/bin/python run.py --benchmark
.venv/bin/python wall_maps.py --generate --out .work/new-wall
.venv/bin/python wall_maps.py --generate --direct
```

`fetch.py` 不带参数只核验文件。没有权重的机器可用 Python 3.11 建立 `.venv`，安装 `requirements.txt` 后运行 `.venv/bin/python fetch.py --host huggingface.co`，也可指定 `hf-mirror.com`。校验后模型加载只读本地文件。参数和代码分别位于 [renderer.py](renderer.py)、[wall_maps.py](wall_maps.py) 和 [geometry.gd](wall/geometry.gd)。

`run.py` 是单独的六项贴图缓存实验，输出到 `.work/latest`，至多缓存六个生成结果。墙体默认从 `wall/data` 加载已生成图片。在不指定 `--out` 时运行 `wall_maps.py --generate` 将更新墙体数据。复拍 Godot 截图和总览可运行以下命令。

```sh
./启动墙体实验.command --resolution 1200x730 --audio-driver Dummy -- --capture
./启动墙体实验.command --headless --script res://sheet.gd
.venv/bin/python verify.py
```

单独复测视觉语言模型可用 `.mlx/bin/python probe_vlm.py`，加 `--free` 复跑第一轮。它使用原有的 mlx-vlm 0.8.4 和项目既有的 [本机权重清单](../zero-hour-context/snapshots.json) 中的 q2，依赖与图像生成环境分开。
