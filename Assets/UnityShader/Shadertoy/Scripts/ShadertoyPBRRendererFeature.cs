using System;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.RenderGraphModule;
using UnityEngine.Rendering.Universal;
using UnityEngine.Experimental.Rendering;

// ============================================================================
//  Shadertoy PBR + IBL 移植 · URP RendererFeature
//
//  这个 Feature 负责把 Shadertoy 的 4 个 Pass 组织成 URP Render Graph 里的
//  4 个全屏 Pass，并管理它们之间的 RenderTexture（包括跨帧的自反馈）。
//
//  每帧的渲染顺序（和 Shadertoy 完全一致）：
//    1. Buffer A : 更新相机状态（4 个像素）
//    2. Buffer B : 环境 Cubemap -> equirect 图 + 球谐系数
//    3. Buffer C : equirect 图 -> 预滤波环境图 atlas + BRDF 积分图
//    4. Image    : 光线步进 9 个球体，PBR 直接光 + IBL，输出到相机颜色
//
//  跨帧反馈：Buffer A / B / C 的 Shadertoy 代码都会读取「自己上一帧」的结果，
//  所以这里每个 Buffer 都分配两张 RT 做 ping-pong（双缓冲），每帧读写交换。
// ============================================================================

public class ShadertoyPBRRendererFeature : ScriptableRendererFeature
{
    [Serializable]
    public class Settings
    {
        [Header("四个 Pass 的材质（由 Tools/Shadertoy 菜单自动生成）")]
        public Material bufferACameraMaterial;
        public Material bufferBDiffuseIBLMaterial;
        public Material bufferCSpecularIBLMaterial;
        public Material imagePBRMaterial;

        [Header("输入贴图")]
        [Tooltip("环境 Cubemap，对应 Shadertoy BufferB 的 iChannel2。\n导入设置：关闭 sRGB、Filter = Bilinear、Wrap = Clamp")]
        public Cubemap environmentCubemap;

        [Tooltip("细节纹理，对应 Shadertoy Image 的 iChannel3。\n导入设置：关闭 sRGB、Wrap = Repeat")]
        public Texture2D detailTexture;

        [Header("渲染时机")]
        [Tooltip("建议保持 AfterRenderingPostProcessing：在最终 Blit 到屏幕之前写入相机颜色")]
        public RenderPassEvent renderPassEvent = RenderPassEvent.AfterRenderingPostProcessing;
    }

    public Settings settings = new Settings();

    private ShadertoyPBRPass m_Pass;
    private bool m_WarnedAboutMissingResources;

    public override void Create()
    {
        m_Pass = new ShadertoyPBRPass(settings);
        m_Pass.renderPassEvent = settings.renderPassEvent;
    }

    public override void AddRenderPasses(ScriptableRenderer renderer, ref RenderingData renderingData)
    {
        // 只有当场景里存在 ShadertoyPBRDriver 时才渲染。
        // 这样即使这个 Renderer 被别的相机误用，也不会影响其它场景。
        if (ShadertoyPBRDriver.Instance == null)
            return;

        // 只处理游戏相机（SceneView / Preview 相机不参与）
        if (renderingData.cameraData.cameraType != CameraType.Game)
            return;

        if (!HasRequiredResources())
        {
            if (!m_WarnedAboutMissingResources)
            {
                m_WarnedAboutMissingResources = true;
                Debug.LogWarning(
                    "[Shadertoy PBR] 材质或贴图没有指定完整，Feature 已跳过。" +
                    "请执行菜单 Tools/Shadertoy/创建 PBR 场景与资源，或在 Renderer 的 Inspector 里手动指定。",
                    this);
            }
            return;
        }

        m_Pass.renderPassEvent = settings.renderPassEvent;
        renderer.EnqueuePass(m_Pass);
    }

    private bool HasRequiredResources()
    {
        Settings s = settings;
        return s.bufferACameraMaterial != null
            && s.bufferBDiffuseIBLMaterial != null
            && s.bufferCSpecularIBLMaterial != null
            && s.imagePBRMaterial != null
            && s.environmentCubemap != null
            && s.detailTexture != null;
    }

    protected override void Dispose(bool disposing)
    {
        m_Pass?.ReleaseBuffers();
        m_Pass = null;
        base.Dispose(disposing);
    }

    // ========================================================================
    //  实际执行渲染的 Pass
    // ========================================================================
    private sealed class ShadertoyPBRPass : ScriptableRenderPass
    {
        private static readonly int FrameId      = Shader.PropertyToID("_ShadertoyFrame");
        private static readonly int ResolutionId = Shader.PropertyToID("_ShadertoyResolution");

        private readonly Settings m_Settings;

        // 三个 Buffer 各需要两张 RT 做 ping-pong
        private readonly PingPongBuffer m_BufferA = new PingPongBuffer("A");
        private readonly PingPongBuffer m_BufferB = new PingPongBuffer("B");
        private readonly PingPongBuffer m_BufferC = new PingPongBuffer("C");

        private int m_Width;
        private int m_Height;
        private bool m_Allocated;

        // Shadertoy 的帧序号（iFrame）。新一次播放或分辨率变化时归零。
        private int m_Frame;
        private int m_LastSessionId = -1;

        public ShadertoyPBRPass(Settings settings)
        {
            m_Settings = settings;
            profilingSampler = new ProfilingSampler("Shadertoy PBR");
        }

        // --------------------------------------------------------------------
        //  RT 的分配 / 释放
        // --------------------------------------------------------------------
        private void EnsureBuffers(int width, int height)
        {
            if (m_Allocated && width == m_Width && height == m_Height)
                return;

            ReleaseBuffers();

            m_Width  = width;
            m_Height = height;

            // RGBA16F：需要保存负的球谐系数、大于 1 的 HDR 颜色和像素级分辨率数值
            GraphicsFormat format = GraphicsFormat.R16G16B16A16_SFloat;

            m_BufferA.Allocate(width, height, format, "_ShadertoyBufferA");
            m_BufferB.Allocate(width, height, format, "_ShadertoyBufferB");
            m_BufferC.Allocate(width, height, format, "_ShadertoyBufferC");

            m_Allocated = true;
            m_Frame = 0;   // 新 RT 里没有上一帧数据，让 Buffer B/C 重新计算
        }

        public void ReleaseBuffers()
        {
            m_BufferA.Release();
            m_BufferB.Release();
            m_BufferC.Release();
            m_Allocated = false;
        }

        // --------------------------------------------------------------------
        //  Render Graph 记录阶段
        // --------------------------------------------------------------------
        public override void RecordRenderGraph(RenderGraph renderGraph, ContextContainer frameData)
        {
            UniversalCameraData cameraData = frameData.Get<UniversalCameraData>();
            UniversalResourceData resourceData = frameData.Get<UniversalResourceData>();

            if (cameraData.camera.cameraType != CameraType.Game)
                return;

            ShadertoyPBRDriver driver = ShadertoyPBRDriver.Instance;
            if (driver == null)
                return;

            int width  = cameraData.cameraTargetDescriptor.width;
            int height = cameraData.cameraTargetDescriptor.height;
            if (width <= 0 || height <= 0)
                return;

            EnsureBuffers(width, height);

            // 新一次播放 / 重新启用场景时，重置帧计数，让 Buffer B/C 重新计算
            if (ShadertoyPBRDriver.SessionId != m_LastSessionId)
            {
                m_LastSessionId = ShadertoyPBRDriver.SessionId;
                m_Frame = 0;
            }

            // 全局帧数据（对应 iFrame / iResolution）
            Shader.SetGlobalInt(FrameId, m_Frame);
            Shader.SetGlobalVector(ResolutionId, new Vector4(width, height, 1.0f / width, 1.0f / height));

            Settings s = m_Settings;

            // 把本次用到的持久 RT 导入 Render Graph。
            // 同一个 RT 只导入一次，保证 Pass 之间的依赖关系能被正确追踪。
            TextureHandle aPrev = renderGraph.ImportTexture(m_BufferA.Previous);
            TextureHandle aCur  = renderGraph.ImportTexture(m_BufferA.Current);
            TextureHandle bPrev = renderGraph.ImportTexture(m_BufferB.Previous);
            TextureHandle bCur  = renderGraph.ImportTexture(m_BufferB.Current);
            TextureHandle cPrev = renderGraph.ImportTexture(m_BufferC.Previous);
            TextureHandle cCur  = renderGraph.ImportTexture(m_BufferC.Current);

            // ---------------- Pass 1：Buffer A（相机状态） ----------------
            AddFullscreenPass(
                renderGraph,
                "Shadertoy Buffer A (Camera)",
                s.bufferACameraMaterial,
                destination: aCur,
                graphReads: new[] { aPrev },
                materialTextures: new Texture[] { m_BufferA.Previous.rt },
                materialTextureNames: new[] { "_PreviousBufferA" });

            // ---------------- Pass 2：Buffer B（漫反射 IBL / 球谐） ----------------
            AddFullscreenPass(
                renderGraph,
                "Shadertoy Buffer B (Diffuse IBL)",
                s.bufferBDiffuseIBLMaterial,
                destination: bCur,
                graphReads: new[] { bPrev },
                materialTextures: new Texture[] { m_BufferB.Previous.rt, s.environmentCubemap },
                materialTextureNames: new[] { "_PreviousBufferB", "_EnvironmentCubemap" });

            // ---------------- Pass 3：Buffer C（高光 IBL 预计算） ----------------
            AddFullscreenPass(
                renderGraph,
                "Shadertoy Buffer C (Specular IBL)",
                s.bufferCSpecularIBLMaterial,
                destination: cCur,
                graphReads: new[] { cPrev, bCur },
                materialTextures: new Texture[] { m_BufferC.Previous.rt, m_BufferB.Current.rt },
                materialTextureNames: new[] { "_PreviousBufferC", "_BufferB" });

            // ---------------- Pass 4：Image（最终 PBR 渲染） ----------------
            AddFullscreenPass(
                renderGraph,
                "Shadertoy Image (PBR)",
                s.imagePBRMaterial,
                destination: resourceData.activeColorTexture,
                graphReads: new[] { aCur, bCur, cCur },
                materialTextures: new Texture[]
                {
                    m_BufferA.Current.rt,
                    m_BufferB.Current.rt,
                    m_BufferC.Current.rt,
                    s.detailTexture
                },
                materialTextureNames: new[] { "_BufferA", "_BufferB", "_BufferC", "_DetailTexture" });

            // 本帧写 Current，下一帧读它，所以交换角色
            m_BufferA.Swap();
            m_BufferB.Swap();
            m_BufferC.Swap();

            m_Frame++;
        }

        // --------------------------------------------------------------------
        //  添加一个全屏材质 Pass 的通用方法
        // --------------------------------------------------------------------
        private void AddFullscreenPass(
            RenderGraph renderGraph,
            string passName,
            Material material,
            TextureHandle destination,
            TextureHandle[] graphReads,
            Texture[] materialTextures,
            string[] materialTextureNames)
        {
            using (var builder = renderGraph.AddRasterRenderPass<FullscreenPassData>(passName, out var passData, profilingSampler))
            {
                passData.material             = material;
                passData.materialTextures     = materialTextures;
                passData.materialTextureNames = materialTextureNames;

                // 声明读依赖（让 Render Graph 知道执行顺序 / 生命周期）
                for (int i = 0; i < graphReads.Length; i++)
                {
                    builder.UseTexture(graphReads[i], AccessFlags.Read);
                }

                // 写入目标（Buffer 的 Current，或相机颜色）
                builder.SetRenderAttachment(destination, 0, AccessFlags.Write);

                // 这些 Pass 是手动 / 有跨帧副作用（写持久 RT），不能被自动剔除
                builder.AllowPassCulling(false);

                builder.SetRenderFunc((FullscreenPassData data, RasterGraphContext context) =>
                {
                    // 绑定材质纹理（RTHandle 的 rt 就是底层 RenderTexture）
                    for (int i = 0; i < data.materialTextures.Length; i++)
                    {
                        data.material.SetTexture(data.materialTextureNames[i], data.materialTextures[i]);
                    }

                    // 画一个全屏三角形（3 个顶点）
                    context.cmd.DrawProcedural(Matrix4x4.identity, data.material, 0, MeshTopology.Triangles, 3);
                });
            }
        }

        private class FullscreenPassData
        {
            public Material material;
            public Texture[] materialTextures;
            public string[] materialTextureNames;
        }
    }

    // ========================================================================
    //  简单封装一对 ping-pong RenderTexture
    // ========================================================================
    private sealed class PingPongBuffer
    {
        public RTHandle Previous { get; private set; }
        public RTHandle Current  { get; private set; }

        private readonly string m_DebugName;

        public PingPongBuffer(string debugName)
        {
            m_DebugName = debugName;
        }

        public void Allocate(int width, int height, GraphicsFormat format, string namePrefix)
        {
            Previous = RTHandles.Alloc(width, height,
                colorFormat: format,
                filterMode: FilterMode.Bilinear,
                wrapMode: TextureWrapMode.Clamp,
                name: namePrefix + "_" + m_DebugName + "_Prev");

            Current = RTHandles.Alloc(width, height,
                colorFormat: format,
                filterMode: FilterMode.Bilinear,
                wrapMode: TextureWrapMode.Clamp,
                name: namePrefix + "_" + m_DebugName + "_Cur");
        }

        public void Swap()
        {
            (Previous, Current) = (Current, Previous);
        }

        public void Release()
        {
            if (Previous != null)
            {
                RTHandles.Release(Previous);
                Previous = null;
            }

            if (Current != null)
            {
                RTHandles.Release(Current);
                Current = null;
            }
        }
    }
}
