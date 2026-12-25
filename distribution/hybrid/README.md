# 本地发行 mac-mlx-coreml-text-v2

[受信发行清单](../../game/inference/mac-mlx-coreml-text-v2.json) · [X3 就绪、预算和恢复](../../game/inference/README.md#协同组合)

## 安装与选择

安装在对局外进行。原 v1 目录和选择保持独立。发行安装入口为 Apple Silicon 原生 Python 3.11，用户目录在 `~/Library/Application Support/Company Command/Inference`。首次安装用 `python3.11 -I -B distribution/hybrid/install.py`。安装器按原件清单复用本机现有资源，缺失时从锁定来源取得，最后发布完整 GPU 目录。为同一版本加装受信辅助包时传 `--aux <辅助包目录>`。系统、芯片或摘要不符则保留必需能力。不同清单拒绝覆盖。安装器的 `--default` 选项才会将新局默认指向 v2，默认选择文件只有受信组合编号，未指定时取 v1。读档不使用此选择替换原件。

本版辅助包绑定 Apple M5 Pro 和 macOS 26.4。每个 GPU 及辅助进程启动时按实际文件核摘要和运行库版本。可选组件包含已编译的 25 个 Core ML 子图、共享嵌入、CPU 系数、来源记录和本机动态库。只在核过来源的本地目录使用。清单与安装器随产品交付，权重和本机缓存不入仓库。对外再分发须按原件授权另行办理。

## 形成发行物

在独立发行环境内使用 Python 3.11、coremltools 9.0、NumPy 1.26.4、protobuf 5.29.5 和系统 Core ML 编译器。原件目录为获准 v1 的 choose。目标目录是本次发行独占的新目录。编译与打包均不得在对局中进行。

```sh
python3.11 -I -B distribution/hybrid/export.py "$CHOOSE" "$AUX"
clang++ -std=c++17 -O3 -arch arm64 -mmacosx-version-min=15.0 -fobjc-arc -dynamiclib -framework Foundation -framework CoreML -framework Accelerate -Wno-deprecated-declarations -Wl,-install_name,@rpath/auxiliary.dylib distribution/hybrid/auxiliary.mm -o "$AUX/auxiliary.dylib"
python3.11 -I -B distribution/hybrid/release.py "$AUX"
```

export 只从锁定张量构造固定图及系数，逐图在对局外编译。origin.json 记录每个源图的规范与权重摘要，release 将本次本机编译缓存逐文件锁定。重新编译得到的不同字节属于新的发行物。已经发出的清单与资源必须保留，另立版本后才发布新组合。不能用重建缓存冒充已存档版本。

CPU 执行分词、嵌入、门控递推、因果注意力、归一化及最终打分。Core ML 只申请 CPU 与 Neural Engine 模式。系统仍可能在 CPU 安排部分算子。实际可用性来自本次装载、租用和窗口余量。图档、数值精度、预算与挂起条件见 X3 文档。
