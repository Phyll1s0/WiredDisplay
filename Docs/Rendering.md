# 从 USB 帧到显示器

[English README](../README.md) · [中文说明](README.zh-CN.md) · [无线预览](Mirroring.md)

## 数据流

```text
iPhone ── USB ── CoreMediaIO / AVFoundation
                      ├─ audio ── AVCaptureAudioPreviewOutput
                      └─ video ── CVPixelBuffer
                                     ├─ 原始 ── AVSampleBufferDisplayLayer
                                     └─ LatestFrame ── PixelView
                                                        ├─ 清晰 / 加强 ── Core Image
                                                        └─ AI 超分 ── Metal CNN
                                                                ↓
                                                         CAMetalLayer
```

[Stream.swift](../Sources/Stream.swift) 只选择 Apple 的混合媒体 iOS 屏幕源。采集队列丢弃迟到帧，原始视频层保持可用，以便切换和恢复。[LatestFrame.swift](../Sources/LatestFrame.swift) 用最近到达的输入替换待处理帧。同一代只安排一次待执行的主队列交付，关闭增强时丢弃旧代任务。

[PixelView.swift](../Shared/PixelView.swift) 用显示器的物理像素设置输出纹理。增强路径限制同时提交的命令缓冲区数量为 2。如果两个位置都被占用，就跳过当前帧。这样可以限制渲染排队，在高负载时可能会掉帧。

## 三条渲染路径

- **原始**直接使用系统视频层。原像素显示也走这条路径，空间不足时等比缩小。
- **清晰和加强**使用 [Core Image Lanczos 缩放](../Shared/FrameRenderer.swift)。横纵方向均放大超过 5% 时应用亮度锐化，参数分别为 0.36 和 0.68。锐化会提升局部对比，也可能在白字周围产生明显的黑边。
- **AI 超分**由 [NeuralScaler.swift](../Sources/NeuralScaler.swift) 和 [Upscale.metal](../Resources/Upscale.metal) 实现。Core Image 先根据图像元数据将输入转换到 sRGB。四层 3 × 3 半精度卷积在输入尺度计算，最后将四通道预测值重排为 2 × 2 亮度残差。合成阶段把残差加到插值底图上，再根据邻域亮度对比调整锐化强度，并限制亮度变化。全程只处理当前帧。

模型的两倍残差网格是中间结果，输出尺寸始终由显示器和[画面模式](../Shared/Placement.swift)决定。目标宽和高都超过输入的 1.2 倍才启用模型。输入任一边大于 4096、纹理分配失败或倍率不够时回到清晰路径。GPU 任务报告错误时切回原始显示。

## 可复现实验

在项目根目录运行。测试需要可用的 Metal GPU，CNN 测试要求兼容的 Apple GPU，无需手机。建议先关闭占用 GPU 的其他应用。

```sh
./test.sh
./test.sh --bench
WIRED_SAMPLE_DIR="$PWD/Docs" ./test.sh --bench
```

最后一条会覆盖 `Docs` 下的四张测试卡图片。它用 Core Graphics 和 Core Text 绘制固定图案，写入 2556 × 1180 的视频范围 NV12 输入，渲染到 3840 × 2160 纹理，截取同一区域并以最近邻放大 3 倍。图片来自合成帧，无需读取手机。字体和图形驱动版本会影响输出。

[测试代码](../Tests/SuperResolution/Bench.swift) 轮换四种渲染顺序，每种先预热 6 帧，再各取 100 帧。它检查角标方向、黑边、原像素模式绕过 AI、边缘对比和光晕。下表是一轮 Apple M5 本机离屏测量，单位为毫秒。

| 路径 | GPU 中位数 | GPU P95 | 开始编码到完成的中位数 |
| --- | ---: | ---: | ---: |
| 清晰 | 5.94 | 7.28 | 19.83 |
| 加强 | 5.52 | 8.57 | 22.66 |
| CNN，关闭局部锐化 | 3.05 | 5.11 | 5.55 |
| AI 超分，开启局部锐化 | 3.71 | 5.36 | 6.06 |

GPU 时间取自 Metal 命令缓冲区的开始与结束时间。最后一列还包括 CPU 编码、排队和等待命令完成。基准测试逐帧等待，实时窗口则允许两份在途命令，二者的耗时不可直接互换。数据受 GPU 负载、温度、系统版本和图像内容影响。这些数值不包含手柄、手机渲染、USB 传输或显示器扫描，不能据此推算端到端延迟或保证帧率。

实机使用时，把鼠标移到底栏左侧的 GPU 数字上查看统计。切换画质后先跳过 8 次预热，再按每组 90 次成功渲染更新一次。切换到原始或原像素时不再采集增强路径的计时。

想检查独立窗口方向，可运行 `./test.sh window`。预期初始箭头向上，上方红黄、下方青蓝。点击预览不会退出，勾选翻转后箭头向下，90 秒后测试窗口自动关闭。

## 模型来源与复核

模型源自 [bloc97/Anime4K 的 Upscale CNN x2 S](https://github.com/bloc97/Anime4K/blob/28535a4aff3deb55707a36c2f2d05009e0cb7fb3/glsl/Upscale/Anime4K_Upscale_CNN_x2_S.glsl)，保留上游 MIT 版权声明。Metal 版本包含全部参数，正常构建和运行都不需要 Python 或联网下载权重。

维护者可用 Python 3 验证上游文件的 SHA-256、63 个卷积矩阵、4 个偏置向量及许可声明。脚本只读取系数，不执行下载的 GLSL。

```sh
curl -fsSL https://raw.githubusercontent.com/bloc97/Anime4K/28535a4aff3deb55707a36c2f2d05009e0cb7fb3/glsl/Upscale/Anime4K_Upscale_CNN_x2_S.glsl -o /tmp/WiredDisplay-CNN.glsl
python3 Tools/import_weights.py /tmp/WiredDisplay-CNN.glsl
```

指定 `--output /tmp/Upscale.metal` 可按仓库中的 Metal 模板重新生成带系数的独立副本。
