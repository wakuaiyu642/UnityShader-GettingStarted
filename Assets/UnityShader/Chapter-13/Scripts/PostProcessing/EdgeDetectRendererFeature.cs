
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using UnityEngine.Rendering.RenderGraphModule;
using UnityEngine.Rendering.RenderGraphModule.Util;

public class EdgeDetectRendererFeature : ScriptableRendererFeature
{
    [System.Serializable]
    public class Settings
    {
        public Material material;

        [Range(0f, 1f)]
        public float edgeOnly = 0f;

        public Color edgeColor = Color.black;

        public Color backgroundColor = Color.white;

        [Range(0.5f, 5f)]
        public float sampleDistance = 1f;

        [Range(0.1f, 10f)]
        public float sensitivityDepth = 1f;

        [Range(0.1f, 10f)]
        public float sensitivityNormals = 1f;
    }

    public Settings settings = new Settings();

    private EdgeDetectPass edgeDetectPass;

    public override void Create()
    {
        edgeDetectPass = new EdgeDetectPass();

        edgeDetectPass.renderPassEvent =
            RenderPassEvent.AfterRenderingOpaques;

        edgeDetectPass.requiresIntermediateTexture = true;
    }

    public override void AddRenderPasses(
        ScriptableRenderer renderer,
        ref RenderingData renderingData)
    {
        if (settings.material == null)
            return;

        // 只处理主摄像机
        if (!renderingData.cameraData.camera.CompareTag("MainCamera"))
            return;

        edgeDetectPass.Setup(settings);

        renderer.EnqueuePass(edgeDetectPass);
    }

    protected override void Dispose(bool disposing)
    {
        edgeDetectPass = null;
    }

    class EdgeDetectPass : ScriptableRenderPass
    {
        private static readonly int EdgeOnlyID =
            Shader.PropertyToID("_EdgeOnly");

        private static readonly int EdgeColorID =
            Shader.PropertyToID("_EdgeColor");

        private static readonly int BackgroundColorID =
            Shader.PropertyToID("_BackgroundColor");

        private static readonly int SampleDistanceID =
            Shader.PropertyToID("_SampleDistance");

        private static readonly int SensitivityID =
            Shader.PropertyToID("_Sensitivity");

        private Settings settings;

        public void Setup(Settings settings)
        {
            this.settings = settings;

            // 请求 URP 生成深度和法线纹理
            ConfigureInput(
                ScriptableRenderPassInput.Depth |
                ScriptableRenderPassInput.Normal
            );
        }

        public override void RecordRenderGraph(
            RenderGraph renderGraph,
            ContextContainer frameData)
        {
            if (settings == null || settings.material == null)
                return;

            UniversalResourceData resourceData =
                frameData.Get<UniversalResourceData>();

            // 不从 BackBuffer 直接采样
            if (resourceData.isActiveTargetBackBuffer)
                return;

            // 当前摄像机颜色纹理
            TextureHandle source =
                resourceData.activeColorTexture;

            // 创建输出纹理描述
            TextureDesc destinationDesc =
                renderGraph.GetTextureDesc(source);

            destinationDesc.name = "EdgeDetectTexture";
            destinationDesc.clearBuffer = false;
            destinationDesc.depthBufferBits = 0;

            // 创建输出纹理
            TextureHandle destination =
                renderGraph.CreateTexture(destinationDesc);

            // 将 C# 参数传给材质
            Material material = settings.material;

            material.SetFloat(
                EdgeOnlyID,
                settings.edgeOnly
            );

            material.SetColor(
                EdgeColorID,
                settings.edgeColor
            );

            material.SetColor(
                BackgroundColorID,
                settings.backgroundColor
            );

            material.SetFloat(
                SampleDistanceID,
                settings.sampleDistance
            );

            material.SetVector(
                SensitivityID,
                new Vector4(
                    settings.sensitivityNormals,
                    settings.sensitivityDepth,
                    0f,
                    0f
                )
            );

            // 使用材质执行全屏 Blit
            RenderGraphUtils.BlitMaterialParameters parameters =
                new RenderGraphUtils.BlitMaterialParameters(
                    source,
                    destination,
                    material,
                    0
                );

            renderGraph.AddBlitPass(
                parameters,
                passName: "Edge Detect Depth Normal"
            );

            // 将输出纹理设为后续渲染使用的摄像机颜色纹理
            resourceData.cameraColor = destination;
        }
    }
}

