# PBR 学习实验室（最简版）

目标：**用真实的球体网格 + 一个手写 URP Shader 理解 PBR**，学完可以直接用到游戏里。
（不是 Shadertoy 那种全屏光线步进——那个是另一个玩法，见 `Assets/UnityShader/Shadertoy/README.md`）

- 场景：`Scene/Scene_PBR_Simple.unity`
- 生成/重建：菜单 **Tools/PBR 学习/创建最简 PBR 场景**
- 使用：直接双击场景 → 按 **Play** 看 Game 视图；**Scene 视图里也能直接看到**（因为是真的网格 + 材质，不需要 RendererFeature）
- 相机 Renderer Index = 1（项目里已有的专用 Renderer），避免旧后处理 Feature 干扰；想用默认 Renderer 改成 0 即可

---

## 1. 场景里有什么

| 对象 | 说明 |
|---|---|
| 3×3 球体 | **行 = Metallic（0 / 0.5 / 1）**，**列 = Smoothness（0.05 / 0.5 / 0.95）** |
| 右侧大球 | DogKnight 的 **Albedo + Normal Map**，演示贴图和法线扰动 |
| 地板 | 白灰泥贴图（平铺），带球体投下的软阴影 |
| 平行光 | 一盏主光，软阴影（PBR 直接光部分） |
| 默认天空盒 | 同时提供**环境光（SH 漫反射）**和**环境反射（预滤波高光）** |
| 后处理 Volume | ACES 色调映射 + 少量 Bloom（游戏的常规收尾） |

3×3 的排布就是 PBR 最直观的「参数地图」：
- 同一行（Metallic 相同）从左到右，**高光从模糊变锐利**（光滑度↑）
- 同一列（Smoothness 相同）从上到下，**从塑料（有颜色、漫反射强）变成金属（只剩彩色反射）**

---

## 2. 文件

```
PBRLearning/
├── Shaders/PBR_Simple.shader      ← 所有的 PBR 计算都在这里（中文注释）
├── Editor/PBRSimpleSetup.cs       ← 一键生成材质 + 场景（想改布局就改它）
├── Materials/                     ← 9 个参数球 + 贴图球 + 地板，共 11 个材质
├── Settings/PBRSimpleVolume.asset ← 后处理 Volume Profile
├── Scene/Scene_PBR_Simple.unity
└── README.md                      ← 本文件
```

---

## 3. Shader 怎么读（建议顺序）

打开 `Shaders/PBR_Simple.shader`，按这个顺序看：

1. **Properties + CBUFFER**：材质的输入（贴图、颜色、Metallic、Smoothness）
2. **`D_GGX` / `V_SmithGGXCorrelated` / `F_Schlick`**：PBR 的 D/G/F 三个函数
3. **`EvaluateDirectBRDF`**：一盏灯的直接光照（核心公式在这里）
4. **`EnvBRDFApprox` / `EvaluateIBL`**：环境光的 Split-Sum 近似
5. **`Frag`**：采样材质 → 算法线 → 算直接光 → 算 IBL → 输出
6. **ShadowCaster / DepthOnly Pass**：游戏里投阴影、写深度必须的两个标准 Pass（直接复用 URP 自带代码）

---

## 4. 公式 ↔ 代码对照

| PBR 公式 | Shader 里的代码 | 说明 |
|---|---|---|
| `D = α² / (π((N·H)²(α²−1)+1)²)` | `D_GGX(NdotH, perceptualRoughness)` | 法线分布，α = roughness² |
| `V = 0.5/(NdotL·√(NdotV²(1−α²)+α²) + NdotV·√(NdotL²(1−α²)+α²))` | `V_SmithGGXCorrelated(...)` | 几何遮蔽 + 1/(4·NdotL·NdotV) 一起算好了 |
| `F = F0 + (1−F0)(1−cosθ)^5` | `F_Schlick(LdotH, F0)` | 菲涅尔，掠射角反射增强 |
| `F0 = lerp(0.04, albedo, metallic)` | `half3 F0 = lerp(...)` | 电介质 4%，金属用反照率颜色 |
| `specular = D·V·F` | `half3 specular = D * Vis * F;` | 镜面项 |
| `kD = (1−F)(1−metallic)` | `half3 kD = (1.0 - F) * (1.0 - metallic);` | 能量守恒，金属没有漫反射 |
| `diffuse = kD · albedo/π` | `half3 diffuse = kD * albedo / PBR_PI;` | Lambert 漫反射 |
| `Lo = (diffuse + specular)·NdotL·Li` | `return (diffuse + specular) * NdotL;` | 乘灯光颜色和衰减后累加 |
| 漫反射 IBL = `SH(N) · albedo · (1−metallic)` | `SampleSH(N)` | Unity 环境球谐（天空盒/Light Probe） |
| 高光 IBL = `prefiltered(R) · (F0·A + B)` | `GlossyEnvironmentReflection` + `EnvBRDFApprox` | Split-Sum 近似 |
| 粗糙度 `α = (1−Smoothness)²` | `perceptualRoughness = 1−_Smoothness`，再在 D/V 里平方 | URP 的 Smoothness 是感知值 |

> 顺带说明：URP 内置的 `UniversalFragmentPBR` 做的是同一套数学，
> 只是它把 D/G/F 换成更省性能的近似（`DirectBRDFSpecular` 等）、并处理了更多特性（ClearCoat、SSAO、LOD 等）。
> 推荐「先看懂这份手写版 → 再去看 URP Lit 源码」。

---

## 5. 和 Shadertoy 移植版的关系

| 环节 | 本场景（游戏 PBR） | Shadertoy 移植版 |
|---|---|---|
| 几何 | 真实球体 Mesh | SDF 光线步进（假几何） |
| 材质 | 材质资产 + 贴图 | 代码里按格子算出来的 |
| 直接光 | Unity 灯光 + 阴影 | 代码里写死 2 个点光源 |
| 环境光 | `SampleSH`（Unity 自动生成） | Buffer B 手算球谐系数 |
| 环境反射 | `GlossyEnvironmentReflection`（反射探针/天空盒） | Buffer C 手算 GGX 预滤波 + BRDF LUT |
| 出口 | 正常 MeshRenderer | RendererFeature 全屏 Pass |
| **BRDF 数学** | **同一套 Cook-Torrance** | **同一套 Cook-Torrance** |

---

## 6. 进阶练习（学习路线）

1. **改参数**：拖动材质的 Metallic / Smoothness，观察同一球体从塑料到金属、从模糊到镜面的变化
2. **加法线**：勾上贴图球的「使用法线贴图」，对比关掉后表面细节的差异
3. **加贴图**：给 9 个球里的某一个换上 Albedo 贴图，观察颜色如何从「材质颜色」变成「纹理 × 颜色」
4. **加第二盏灯**：在场景里加一个 Point Light，然后在 Shader 里加
   `#pragma multi_compile _ _ADDITIONAL_LIGHTS`，用 `GetAdditionalLightsCount()` / `GetAdditionalLight(i, positionWS)` 遍历。
   ⚠️ 注意：如果 Renderer 的 Rendering Path 是 **Forward+**，需要改用 URP 的 `LIGHT_LOOP_BEGIN` 集群循环宏（可以对照 URP Lit 源码）
5. **换反射探针**：在场景里放一个 Reflection Probe（Baked 后烘焙），观察金属球上的反射从「天空盒」变成「房间环境」
6. **对照 URP Lit**：把某个球换成 `Universal Render Pipeline/Lit` 材质、参数调到一样，对比两者的差异
7. **读源码**：`Library/PackageCache/com.unity.render-pipelines.universal*/ShaderLibrary/Lighting.hlsl` → `UniversalFragmentPBR`

---

## 7. 说明 / 已知限制

- 本 Shader 只处理**一盏主光 + 环境 IBL**，这是学习 PBR 核心公式的最小集合；多灯/Forward+/SSAO/贴图流（Metallic Map）留作练习
- 相机使用了项目的专用 Renderer（index 1），只是为了绕开旧后处理 Feature 的干扰；正常游戏里用默认 Renderer 即可
- HDR 与后处理依赖当前 URP 管线资产（项目里已开启 HDR）
- 所有颜色都按 **Linear** 计算，最后交给 ACES 色调映射输出
