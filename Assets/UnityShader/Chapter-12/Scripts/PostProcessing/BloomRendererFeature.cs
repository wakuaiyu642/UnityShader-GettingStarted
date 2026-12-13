
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.RenderGraphModule;
using UnityEngine.Rendering.RenderGraphModule.Util;
using UnityEngine.Rendering.Universal;

public class BloomRendererFeature : ScriptableRendererFeature
{
    [System.Serializable]
    public class Settings
    {
        public Material bloomMaterial;

        [Range(0, 4)]
        public int iterations = 3;

        [Range(0.2f, 3.0f)]
        public float blurSpread = 0.6f;

        [Range(1, 8)]
        public int downSample = 2;

        [Range(0.0f, 4.0f)]
        public float luminanceThreshold = 0.6f;

        [Range(0.0f, 3.0f)]
        public float bloomIntensity = 1.0f;

        public RenderPassEvent renderPassEvent =
            RenderPassEvent.BeforeRenderingPostProcessing;
    }

    public Settings settings = new Settings();

    private BloomRenderPass bloomPass;

    //创建BloomRenderPass，初始化渲染时机
    public override void Create()
    {
        bloomPass = new BloomRenderPass();
        bloomPass.renderPassEvent = settings.renderPassEvent;
    }

    //检查配置，把参数交给BloomRenderPass，并将它加入urp渲染队列
    public override void AddRenderPasses(
        ScriptableRenderer renderer,
        ref RenderingData renderingData)
    {
        if (settings.bloomMaterial == null)
            return;

        bloomPass.Setup(
            settings.bloomMaterial,
            settings.iterations,
            settings.blurSpread,
            settings.downSample,
            settings.luminanceThreshold,
            settings.bloomIntensity
        );

        renderer.EnqueuePass(bloomPass);//将bloomPass加入渲染队列，确保在AfterRenderingPostProcessing事件前渲染
    }

    //负责安排bloom的具体渲染工作
    class BloomRenderPass : ScriptableRenderPass
    {
        private Material material;
        private int iterations;
        private float blurSpread;
        private int downSample;
        private float luminanceThreshold;
        private float bloomIntensity;

        private static readonly int LuminanceThresholdID =
            Shader.PropertyToID("_LuminanceThreshold");

        private static readonly int BlurSizeID =
            Shader.PropertyToID("_BlurSize");

        private static readonly int BloomIntensityID =
            Shader.PropertyToID("_BloomIntensity");

        public BloomRenderPass()
        {
            // 这个 Pass 需要读取摄像机颜色纹理
            requiresIntermediateTexture = true;
        }

        public void Setup(
            Material bloomMaterial,
            int iterationCount,
            float spread,
            int downSampleValue,
            float threshold,
            float intensity)
        {
            material = bloomMaterial;
            iterations = Mathf.Max(0, iterationCount);
            blurSpread = spread;
            downSample = Mathf.Max(1, downSampleValue);
            luminanceThreshold = threshold;
            bloomIntensity = intensity;
        }

        public override void RecordRenderGraph(
            RenderGraph renderGraph,
            ContextContainer frameData)
        {
            if (material == null)
                return;

            // 1. 获取摄像机当前颜色纹理
            UniversalResourceData resourceData =
                frameData.Get<UniversalResourceData>();

            UniversalCameraData cameraData =
                frameData.Get<UniversalCameraData>();

            // 没有中间纹理时读不到相机颜色，直接跳过
            if (resourceData.isActiveTargetBackBuffer)
            {
                Debug.LogWarning(
                    "Bloom requires an intermediate color texture");
                return;
            }

            TextureHandle source = resourceData.activeColorTexture;

            // 2. 创建降采样后的纹理描述
            RenderTextureDescriptor desc =
                cameraData.cameraTargetDescriptor;

            desc.width = Mathf.Max(1, desc.width / downSample);
            desc.height = Mathf.Max(1, desc.height / downSample);
            desc.msaaSamples = 1;
            desc.depthBufferBits = 0;
            desc.useMipMap = false;
            desc.autoGenerateMips = false;

            // 3. 创建三张降采样纹理
            TextureHandle brightTexture =
                UniversalRenderer.CreateRenderGraphTexture(
                    renderGraph, desc, "Bloom Bright", false,
                    FilterMode.Bilinear);

            TextureHandle blurTextureA =
                UniversalRenderer.CreateRenderGraphTexture(
                    renderGraph, desc, "Bloom Blur A", false,
                    FilterMode.Bilinear);

            TextureHandle blurTextureB =
                UniversalRenderer.CreateRenderGraphTexture(
                    renderGraph, desc, "Bloom Blur B", false,
                    FilterMode.Bilinear);

            // ------------------------------------------------
            // Pass 0：提取亮部
            // ------------------------------------------------

            var extractProperties = new MaterialPropertyBlock();
            extractProperties.SetFloat(
                LuminanceThresholdID, luminanceThreshold);

            var extractParameters =
                new RenderGraphUtils.BlitMaterialParameters(
                    source,
                    brightTexture,
                    material,
                    0,
                    extractProperties,
                    RenderGraphUtils.FullScreenGeometryType.ProceduralTriangle
                );

            renderGraph.AddBlitPass(
                extractParameters,
                "Bloom Extract Bright"
            );

            // ------------------------------------------------
            // Pass 1、2：竖直 + 水平高斯模糊
            // ------------------------------------------------

            TextureHandle currentTexture = brightTexture;

            for (int i = 0; i < iterations; i++)
            {
                // 每轮迭代逐渐扩大采样间隔
                float currentBlurSize = 1.0f + i * blurSpread;

                var verticalProperties = new MaterialPropertyBlock();
                verticalProperties.SetFloat(
                    BlurSizeID, currentBlurSize);

                var verticalParameters =
                    new RenderGraphUtils.BlitMaterialParameters(
                        currentTexture,
                        blurTextureA,
                        material,
                        1,
                        verticalProperties,
                        RenderGraphUtils.FullScreenGeometryType.ProceduralTriangle
                    );

                renderGraph.AddBlitPass(
                    verticalParameters,
                    $"Bloom Vertical Blur {i}"
                );

                var horizontalProperties = new MaterialPropertyBlock();
                horizontalProperties.SetFloat(
                    BlurSizeID, currentBlurSize);

                var horizontalParameters =
                    new RenderGraphUtils.BlitMaterialParameters(
                        blurTextureA,
                        blurTextureB,
                        material,
                        2,
                        horizontalProperties,
                        RenderGraphUtils.FullScreenGeometryType.ProceduralTriangle
                    );

                renderGraph.AddBlitPass(
                    horizontalParameters,
                    $"Bloom Horizontal Blur {i}"
                );

                // 本轮模糊结果成为下一轮的输入
                currentTexture = blurTextureB;
            }

            // ------------------------------------------------
            // Pass 3：把模糊结果以加色方式叠回相机颜色
            // ------------------------------------------------

            var compositeProperties = new MaterialPropertyBlock();
            compositeProperties.SetFloat(
                BloomIntensityID, bloomIntensity);

            renderGraph.AddBlitPass(
                new RenderGraphUtils.BlitMaterialParameters(
                    currentTexture,
                    source,
                    material,
                    3,
                    compositeProperties,
                    RenderGraphUtils.FullScreenGeometryType.ProceduralTriangle
                ),
                "Bloom Composite"
            );
        }
    }
}
