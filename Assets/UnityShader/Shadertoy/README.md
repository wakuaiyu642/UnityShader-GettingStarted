# Shadertoy PBR + IBL → Unity 6 / URP 17 移植说明

> 原始 Shader：<https://www.shadertoy.com/view/3tlBW7>  
> 作者：**al-ro**（2021，MIT License，见文末）  
> 移植目标：**Unity 6（6000.6.4f1）+ URP 17.6（Render Graph）**，不使用内置管线  
> 场景：`Scene/Scene_Shadertoy_PBR.unity`（新建，不影响项目里其它场景）

---

## 1. 怎么运行

1. 菜单 **Tools/Shadertoy/创建 PBR 场景与资源**（已执行过；重复执行会重建资源并重新保存场景）
2. 菜单 **Tools/Shadertoy/打开 PBR 场景**
3. 按 **Play**：Game 视图会显示 9 个球体的 PBR 场景
4. **按住鼠标左键拖动**：旋转相机（对应 Shadertoy 的 iMouse 行为）
5. 选中场景里的 `Shadertoy PBR Driver` → 右键 **重置相机与 IBL 缓存**：回到初始视角并重新计算环境光

> 工程用的是 Linear 色彩空间（Project Settings > Player > Color Space = Linear），
> 所有颜色计算在 Shader 内都是线性的，最后由 Unity 自动做 sRGB 输出，不需要手动 gamma。

---

## 2. 文件结构（全部在 `Assets/UnityShader/Shadertoy/`）

| 路径 | 说明 |
|---|---|
| `Shaders/ShadertoyCommon.hlsl` | 公共宏 / 常量 / 全局帧数据 / 全屏三角形顶点着色器 / `dot_c`、`pixarONB` 等工具函数（对应 Shadertoy 的 Common tab） |
| `Shaders/BufferA_Camera.shader` | 相机状态 Pass：用 4 个像素保存极角、相机位置、分辨率、鼠标按键（对应 Buffer A） |
| `Shaders/BufferB_DiffuseIBL.shader` | 环境 Cubemap → equirect 经纬图 + 球谐 4x4 矩阵（对应 Buffer B） |
| `Shaders/BufferC_SpecularIBL.shader` | equirect → 5 级 roughness 预滤波图集 + BRDF 积分图（对应 Buffer C） |
| `Shaders/Image_PBR.shader` | SDF 光线步进 9 个球体 + 直接光 + 漫反射/高光 IBL + ACES（对应 Image） |
| `Scripts/ShadertoyPBRRendererFeature.cs` | URP Render Graph 渲染功能：把 4 个 Shader 组织成 4 个全屏 Pass，管理 3 组 ping-pong RenderTexture |
| `Scripts/ShadertoyPBRDriver.cs` | 驱动脚本：每帧写入 iTime / iMouse，提供重置按钮，同时作为「本场景是否启用」的开关 |
| `Editor/ShadertoyPBRSetup.cs` | 一键搭建工具：生成材质、占位贴图、专用 Renderer，并把 Renderer 追加进当前 URP 管线 |
| `Settings/Materials/` | 4 个 Pass 对应的材质（自动生成） |
| `Settings/ShadertoyRenderer.asset` | 专用 UniversalRendererData（只挂了本 Feature，不会影响 Adam 等现有 Renderer） |
| `Textures/` | 占位环境 Cubemap / 细节纹理（拿到原版贴图后替换） |
| `Scene/Scene_Shadertoy_PBR.unity` | 新建场景（Main Camera + Shadertoy PBR Driver） |

---

## 3. 管线数据流（和原版一致）

```
                 ┌─────────────────────────────┐
 环境 Cubemap ──►│ Buffer B：球谐 SH + 经纬图   │──► BufferB_RT
                 └─────────────────────────────┘
                              │
                              ▼
                 ┌─────────────────────────────┐
     鼠标/时间 ─►│ Buffer A：相机状态（4 像素）  │──► BufferA_RT
                 └─────────────────────────────┘
                              │
                              ▼
                 ┌─────────────────────────────┐
  BufferB_RT ───►│ Buffer C：GGX 预滤波 + BRDF │──► BufferC_RT
                 └─────────────────────────────┘
                              │
              ┌───────────────┴────────────────┐
              ▼                                ▼
     BufferA/B/C + 细节纹理 ──────────► Image：最终 PBR 输出到相机颜色
```

- Buffer A / B / C 都会读取「自己上一帧」的内容，所以每个 Buffer 分配两张 RT 做 **ping-pong**：
  本帧读 `Previous`、写 `Current`，记录完 Pass 后交换。
- 三张 Buffer 的格式都是 **RGBA16F**：需要保存负的球谐系数、大于 1 的 HDR 颜色、以及分辨率数值。
- Buffer B / C 非常贵（1024 次采样），所以原版只在 **第 0 帧 / 第 10 帧 / 环境贴图变化** 时才真正重算，
  其余帧直接拷贝上一帧。Unity 侧用 C# 的 `m_Frame` 复刻了这套逻辑。
- 帧计数在新一次 Play / 分辨率变化时归零，保证 Buffer B / C 一定会重新计算。

---

## 4. Shadertoy 概念 ↔ Unity 实现对照

| Shadertoy | Unity 里对应 | 说明 |
|---|---|---|
| 一个 Pass 的全屏片元着色器 | 一个 `Shader` + `DrawProcedural(3)` 全屏三角形 | 不需要 Quad 物体 |
| `iChannel0`（读自己上一帧） | 材质贴图 `_PreviousBufferX` + ping-pong RT | DX11 里 `Load()` 精确读像素 |
| `iChannel1/2` | `_BufferB`、`_BufferC` 等 | 由 RendererFeature 每帧绑定 |
| `iResolution` / `iFrame` / `iMouse` | `_ShadertoyResolution` / `_ShadertoyFrame` / `_ShadertoyMouse` 全局 uniform | `ShadertoyPBRDriver` + RendererFeature 每帧写入 |
| `texture(iChannel, uv, lod)` | `SAMPLE_TEXTURE2D_LOD(...)` | mip 层级只在 `ENV_FILTERING` 打开时用到 |
| `texelFetch(iChannel, ivec2(x,y), 0)` | `TEXTURE2D.Load(int3(x, y, 0))` | 不受过滤/寻址模式影响 |
| 多个 Render Target 来回写 | Render Graph 的 `ImportTexture` + 4 个 Raster Pass | URP 17 必须用 Render Graph，旧的 `Graphics.Blit` / `Execute` 写法无效 |

---

## 5. 移植中的三个关键坑（学习重点）

### 5.1 Render Graph 全屏 Pass 的写法

URP 6000.4 起 **只支持 Render Graph**，自定义 Pass 必须实现：

```csharp
public override void RecordRenderGraph(RenderGraph renderGraph, ContextContainer frameData)
```

每次 `AddRasterRenderPass` 里：

1. `builder.UseTexture(...)` 声明读依赖
2. `builder.SetRenderAttachment(...)` 声明写目标
3. `builder.SetRenderFunc(...)` 里 `cmd.DrawProcedural` 画全屏三角形

跨帧的持久 RT 用 `RTHandles.Alloc` 分配、`renderGraph.ImportTexture` 导入。

### 5.2 fragCoord 的上下方向

Shadertoy 的 `fragCoord` 原点在**左下角**。在 Unity 里：

- 我们这条链路是「写入相机颜色 → URP 最终 Blit 到屏幕」，最终 Blit 会做一次 Y 翻转；
- 实测下来 **`SV_Position.y` 已经是 0 在屏幕底部**，所以 `ShadertoyFragCoord()` 直接返回像素坐标、
  **不要**再翻转（早期版本多翻了一次，导致整个画面上下颠倒）。

代码里保留了 `ShadertoyFragCoord()` 这一个函数作为唯一入口，方便以后换管线时调整。

### 5.3 色彩空间与 Cubemap 导入

- 原版 `getRadiance()` 里有一句 `inv_gamma(texture(cubemap, dir))`：
  Shadertoy 的纹理是 **gamma 空间存储**的，光照计算前要转线性。
- 所以 Unity 里环境 Cubemap 必须 **关闭 sRGB（sRGB Texture = false）**，
  让采样值保持 gamma 空间，再由 shader 里的 `inv_gamma()` 转线性。
  如果打开 sRGB，就会 **双重 gamma**，画面发灰发亮。
- 细节纹理（iChannel3）是当数据图用的，同样关闭 sRGB，Wrap 用 Repeat（三平面映射需要平铺）。
- 工程是 Linear 色彩空间，Image Pass 最后**不再手动 `gamma()`**（只有 Gamma 色彩空间的项目才需要）。

---

## 6. 输入贴图说明

### 环境 Cubemap（已内置 Uffizi Gallery）

原版用的是 Shadertoy Cubemaps 里的 **Uffizi Gallery**，它来自 Paul Debevec 的 Light Probe
Image Gallery（<https://www.pauldebevec.com/Probes/>，版权 © 1998/1999 Paul Debevec）。

本工程已经内置了转换好的 `Textures/Env_Uffizi.png`（2048×1024 equirect）：
用官方 `uffizi_probe.hdr`（角度图）按论文映射公式转成 equirect，并做了 gamma 编码，
使整体亮度和 Shadertoy 的 LDR Cubemap 接近。

> 导入设置：Cube + Latitude-Longitude、**sRGB 关闭**、Clamp、Bilinear。
> 工具菜单「把选中的贴图设为环境 Cubemap」会自动设置好这些。

### 细节纹理（目前是占位，可替换）

Image 的 `iChannel3` 是一张「灰色平滑噪声」贴图（Shadertoy 内置的 Grey Noise）。
本工程现在用的是 `Textures/Detail_Placeholder.png`（程序生成的占位噪声），
所以球面上的细节法线 / 金属斑块分布和原版会有差异。

想完全还原的话，把原版贴图放进工程，然后：

1. 把贴图放进工程（例如 `Textures/Detail_GreyNoise.png`）
2. 选中它 → 菜单 **Tools/Shadertoy/把选中的贴图设为细节纹理**
3. 工具会自动设置：sRGB 关闭、Wrap = Repeat、开启 mipmap，并写入 Renderer Feature

> 也可以直接拖进 `ShadertoyRenderer` 的 Feature 设置里的 `Detail Texture` 字段。

---

## 7. 性能说明

- Buffer B（球谐）：每帧只在首帧 / 环境变化时计算；其余帧只是 1 次全屏拷贝。
- Buffer C（预滤波 + BRDF）：画质开销最大，只在第 0 帧、第 10 帧、环境变化时计算；
  其余帧也是全屏拷贝。**所以进入 Play 后的前几帧会明显卡一下，这是正常的。**
- Image Pass 每帧执行：128 步 SDF + 2 个软阴影 + PBR。
- 如果觉得慢，可以把 `ShadertoyCommon.hlsl` 里的 `SH_SAMPLE_COUNT` / `SAMPLE_COUNT` /
  `BRDF_SAMPLE_COUNT` 调小（例如 256），画质会略降。

---

## 8. 与项目现有 URP 配置的关系

- 当前激活管线：`Assets/UnityTechnologies/Adam Character Pack/Settings/URP-Pipeline.asset`
- 搭建工具在它的 Renderer 列表末尾**追加**了一个专用 Renderer：
  `Assets/UnityShader/Shadertoy/Settings/ShadertoyRenderer.asset`
  （默认 Renderer 仍然是 index 0，其它场景不受影响）
- 本场景的 Main Camera 的 **Renderer Index = 1**，指向这个专用 Renderer。
- 如果想撤销：把管线资产的 Renderer 列表里第二项删掉，或者把场景相机 Renderer Index 改回 0 即可。

---

## 9. 建议的阅读顺序

1. `ShadertoyCommon.hlsl`：先认识全局帧数据和工具函数
2. `BufferA_Camera.shader`：最简单，理解「像素当状态内存」
3. `BufferB_DiffuseIBL.shader`：球谐（SH）把环境光压成 4x4 矩阵
4. `BufferC_SpecularIBL.shader`：GGX 重要性采样 + Split-Sum BRDF
5. `Image_PBR.shader`：SDF 光线步进 + 直接光 + IBL 合成
6. `ShadertoyPBRRendererFeature.cs`：最后看 C#，理解 4 个 Pass 怎么串起来

---

## 10. 许可证

```
Copyright (c) 2021 al-ro

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
