# Unity Shader 入门精要 · 学习记录

跟着《Unity Shader 入门精要》（冯乐乐）逐章动手实现的 Unity Shader 练习工程，记录每个效果的实现代码与运行效果。

> 引擎：**Unity 6000.6.4f1** ｜ 管线：**Universal Render Pipeline 17.6.0**（URP，非内置管线）

## 打开方式

1. Unity Hub → Add → 选择本仓库根目录（含 `Assets` / `ProjectSettings` 的文件夹）
2. 用 Unity 6（6000.6.x）打开，等待资源导入与着色器编译完成
3. 打开 `Assets/UnityShader/<章节>/Scene/` 下的场景，点 Play 查看效果

> 仓库为控制体积，只保留了 `Assets/UnityShader`、URP 管线配置（`Assets/UnityTechnologies/Adam Character Pack/Settings`、`Assets/Settings`）、`ProjectSettings` 与 `Packages`。原工程中部分第三方人物/场景资源（Adam Character Pack、DogKnight 等）未上传，个别场景可能提示模型或预制体缺失，不影响 Shader 代码与本章场景的查看。

## 目录结构

```
Assets/
  UnityShader/
    10AdvancedTexture/   # 第 10 章 高级纹理：立方体纹理、渲染纹理、程序纹理
    20261108_9_4_2/      # 第 9 章 9.4.2 前向渲染路径
    Chapter-11/          # 第 11 章 让画面动起来：广告牌、序列帧、滚动背景、水
    Chapter-12/          # 第 12 章 屏幕后处理：Bloom、高斯模糊、运动模糊、调色、边缘检测
    Chapter-13/          # 第 13 章 基于深度和法线的后处理：全局雾、深度法线边缘检测
    PBRLearning/         # PBR 基础练习
    Shadertoy/           # Shadertoy 风格的多 Pass PBR
  Settings/              # URP 默认管线配置
  UnityTechnologies/Adam Character Pack/Settings/  # 工程实际使用的 URP Pipeline / Renderer
ProjectSettings/         # 工程设置（Graphics 指向 URP-Pipeline.asset）
Packages/                # 包依赖清单
docs/screenshots/        # README 效果图
```

## 效果图

### 第 9 章 · 前向渲染路径（9.4.2）

`Chapter9-ForwardRendering.shader` — 逐光源的前向渲染，多个 Pass 叠加。

![前向渲染](docs/screenshots/9-4-2-forward.jpg)

### 第 10 章 · 高级纹理

| 10.1 立方体纹理 | 10.1 反射 |
| --- | --- |
| ![立方体纹理](docs/screenshots/10-1-1-cubemap.jpg) | ![反射](docs/screenshots/10-1-3-reflection.jpg) |

| 10.1 菲涅尔 | 10.1 折射 |
| --- | --- |
| ![菲涅尔](docs/screenshots/10-1-4-fresnel.jpg) | ![折射](docs/screenshots/10-1-5-refraction.jpg) |

| 10.2 渲染纹理 | 10.2 镜面效果 |
| --- | --- |
| ![渲染纹理](docs/screenshots/10-2-1-rendertexture.jpg) | ![镜面](docs/screenshots/10-2-2-mirror.jpg) |

> 10.3 程序纹理（`Scene_10_3_1`）由 `ProceduralTextureGeneration` 在运行时生成纹理，需 Play 模式查看；11.2.1 滚动背景同理，运行时才给 Quad 赋贴图，未附静态截图。

### 第 11 章 · 让画面动起来

| 11.2 广告牌（Billboard） | 11.3 水波（Water） |
| --- | --- |
| ![广告牌](docs/screenshots/11-2-2-billboard.jpg) | ![水波](docs/screenshots/11-3-1-water.jpg) |

| 11.3 序列帧动画 |  |
| --- | --- |
| ![序列帧](docs/screenshots/11-3-2-image-sequence.jpg) |  |

### 第 12 章 · 屏幕后处理

| 12.2 调色 / 樱花对比图 A | 12.2 调色 / 樱花对比图 B |
| --- | --- |
| ![樱花 A](docs/screenshots/12-2-sakura0.jpg) | ![樱花 B](docs/screenshots/12-2-sakura1.jpg) |

场景 `Scene_12_2` 中两张樱花图（`sakura0` / `sakura1`）在相机视角里前后重叠（z 相差 0.31），上图分别为单独显示时的画面。

| 12.6 运动模糊 |
| --- |
| ![运动模糊](docs/screenshots/12-6-motion-blur.jpg) |

> 第 12 章的 Bloom / 高斯模糊 / 边缘检测以 URP `ScriptableRendererFeature` 形式挂在 `URP-Renderer.asset` 上（`Assets/UnityShader/Chapter-12/Scripts/PostProcessing/`）。Bloom 的 `RecordRenderGraph` 在 `isActiveTargetBackBuffer` 时会跳过，且相机需开启 Post Processing、亮度阈值（默认 1.58）只对 HDR 高亮生效，因此普通 LDR 贴图场景里几乎看不到泛光。
>
> 实测即使把亮度阈值降到 0.5、强度提到 2.5、开启相机后处理并进入 Play 模式，Bloom Pass 仍未输出任何泛光（边缘检测 Feature 同条件下可以正常出图），因此本章暂未附 Bloom 效果图，`BloomRendererFeature` 的 RenderGraph 实现待排查。

### 第 13 章 · 基于深度和法线的后处理

`GlobalFog.shader` / `FogWithDepthTexture.shader` / `EdgeDetectDepthNormal.shader`

![全局雾](docs/screenshots/13-3-global-fog.jpg)

| 边缘检测（叠加在原画面上） | 边缘检测（白底，只显示边缘） |
| --- | --- |
| ![边缘检测叠加](docs/screenshots/13-edge-overlay.jpg) | ![边缘检测](docs/screenshots/13-edge-only.jpg) |

上图为 `EdgeDetectDepthNormal`（`EdgeDetectRendererFeature` + `EdgeDetectDepthNormalMat`）在 `Scene_12_6` 上的效果：左图 `edgeOnly = 0` 把黑色描边叠在原画面上，右图 `edgeOnly = 1` 只输出白底黑边的深度/法线边缘。注意该 Feature 默认 `m_Active = 0`，且需要相机开启 Post Processing 才会执行（`AfterRenderingPostProcessing` 注入点）。

### PBR 与 Shadertoy

| PBR 基础 | Shadertoy 多 Pass PBR |
| --- | --- |
| ![PBR](docs/screenshots/pbr-simple.jpg) | ![Shadertoy](docs/screenshots/shadertoy-pbr.jpg) |

## 章节与代码索引

| 章 | 场景 | 主要 Shader / 脚本 |
| --- | --- | --- |
| 9.4.2 | `Scene_9_4_2` | `Chapter9-ForwardRendering.shader` |
| 10.1 | `Scene_10_1_1/3/4/5` | `Chapter10-Reflection/Refraction/Fresnel/Mirror.shader`、`Chapter7-SingleTexture.shader` |
| 10.2 | `Scene_10_2_1/2` | `Chapter10-Mirror.shader`、`Chapter10-GlassRefraction.shader`、`Chapter10-Reflection.shader` |
| 10.3 | `Scene_10_3_1` | `Scripts/SetProperty/ProceduralTextureGeneration.cs` |
| 11.2 | `Scene_11_2_1/2` | `Chapter11-ScrollingBackground.shader`、`Chapter11-Billboard.shader` |
| 11.3 | `Scene_11_3_1/2` | `Chapter11-Water.shader`、`Chapter11-ImageSequenceAnimation.shader` |
| 12 | `Scene_12_2/6` | `Bloom.shader`、`GaussianBlur.shader`、`MotionBlur.shader`、`Chapter12-BrightnessSaturationAndContrast.shader`、`Chapter12-EdgeDetection.shader` 及对应 RendererFeature |
| 13 | `Scene_13_3` | `GlobalFog.shader`、`FogWithDepthTexture.shader`、`EdgeDetectDepthNormal.shader`、`CameraMotionBlur.shader` |
| PBR | `Scene_PBR_Simple` | `PBR_Simple.shader` |
| Shadertoy | `Scene_Shadertoy_PBR` | `BufferA_Camera / BufferB_DiffuseIBL / BufferC_SpecularIBL / Image_PBR` |

## 说明

- 仅供学习交流，Shader 与场景代码随书练习，书籍版权归原作者所有。
- URP 下自定义后处理不使用 `OnRenderImage`，而是 `ScriptableRendererFeature` + RenderGraph。
- 本仓库未包含 `Assets/UnityShader/Practice/Dissolve`（溶解效果练习）。
