using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using UnityEngine.Rendering.RenderGraphModule;

public class GlobalFogRendererFeature : ScriptableRendererFeature
{
    //1.雾效参数
    [System.Serializable]
    public class FogSettings
    {
        public Color fogColor = Color.gray;
        public float fogDensity = 1f;
        public float fogStart = 0f;
        public float fogEnd = 10f;   
    }

    public Shader fogShader;
    public FogSettings settings = new FogSettings();

    //2.运行时资源
    private Material fogMaterial;
    private GlobalFogRenderPass fogPass;

    //3.初始化
    public override void Create()
    {   
        //检查Shader是否存在
        if (fogShader == null)
            return;
        //创建Material
        fogMaterial = CoreUtils.CreateEngineMaterial(fogShader);

        fogPass = new GlobalFogRenderPass();
        fogPass.renderPassEvent = RenderPassEvent.AfterRenderingPostProcessing;//在后处理渲染完成后执行
        fogPass.ConfigureInput(ScriptableRenderPassInput.Depth);//开启深度图输入
    }

    //4.将Pass加入渲染流程
    public override void AddRenderPasses(ScriptableRenderer renderer, ref RenderingData renderingData)
    {
        if (fogMaterial == null || fogPass == null)
            return;
        if (!renderingData.cameraData.camera.CompareTag("MainCamera"))
            return;

        fogPass.Setup(fogMaterial, settings);

        renderer.EnqueuePass(fogPass);//将Pass加入渲染流程
    }

    //5.释放资源
    protected override void Dispose(bool disposing)
    {
        CoreUtils.Destroy(fogMaterial);//在资源释放阶段销毁Material
    }
    

    //真正执行雾效渲染Pass
    private class GlobalFogRenderPass : ScriptableRenderPass
    {   
        private Material material;
        private FogSettings settings;

        //6.接收外部数据
        public void Setup(Material material, FogSettings settings)
        {
            this.material = material;
            this.settings = settings;
        }

        //7.计算视锥体四角射线
        private Matrix4x4 CalculateFrustumCorners(Camera camera)
        {
            Matrix4x4 frustumCorners = Matrix4x4.identity;

            float fov = camera.fieldOfView;
            float near = camera.nearClipPlane;//近裁剪平面距离摄像机的距离
            float aspect = camera.aspect;//宽高比

            float halfHeight = near * Mathf.Tan(fov * 0.5f * Mathf.Deg2Rad);//Deg2Rad是角度转换为弧度的常量，因为Tan函数需要弧度作为参数
            Vector3 toRight = camera.transform.right * halfHeight * aspect;
            Vector3 toTop = camera.transform.up * halfHeight;

            Vector3 topLeft = camera.transform.forward * near + toTop - toRight;
            Vector3 topRight = camera.transform.forward * near + toTop + toRight;
            Vector3 bottomLeft = camera.transform.forward * near - toTop - toRight;
            Vector3 bottomRight = camera.transform.forward * near - toTop + toRight;

            float scale = topLeft.magnitude / near;//topLeft.magnitude是左上角向量的长度

            topLeft.Normalize();
            topLeft *= scale;

            topRight.Normalize();
            topRight *= scale;

            bottomLeft.Normalize();
            bottomLeft *= scale;

            bottomRight.Normalize();
            bottomRight *= scale;

            frustumCorners.SetRow(0, bottomLeft);
            frustumCorners.SetRow(1, bottomRight);
            frustumCorners.SetRow(2, topRight);
            frustumCorners.SetRow(3, topLeft);

            return frustumCorners;
        }

        //8.RenderGraph执行所需的数据
        private class PassData
        {
            public TextureHandle source;
            public TextureHandle depth;

            public Material material;
            public Matrix4x4 frustumCorners;

            public Color fogColor;
            public float fogDensity;
            public float fogStart;
            public float fogEnd;
        }

        //9.记录RenderGraph渲染任务
        public override void RecordRenderGraph(RenderGraph renderGraph, ContextContainer frameData)
        {
            UniversalResourceData resourceData = frameData.Get<UniversalResourceData>();
            UniversalCameraData cameraData = frameData.Get<UniversalCameraData>();

            TextureHandle source = resourceData.activeColorTexture;
            TextureHandle depth = resourceData.cameraDepthTexture;

            Camera camera = cameraData.camera;
            Matrix4x4 frustumCorners = CalculateFrustumCorners(cameraData.camera);

            RenderTextureDescriptor descriptor = cameraData.cameraTargetDescriptor;
            
            descriptor.depthBufferBits = 0;
            descriptor.msaaSamples = 1;

            TextureHandle destination = UniversalRenderer.CreateRenderGraphTexture(
                renderGraph,
                descriptor,
                "_GlobalFogTexture",
                false
            );

            using (var builder = renderGraph.AddRasterRenderPass<PassData>("Global Fog Pass", out var passData))
            {
                passData.source = source;
                passData.depth = depth;
                passData.material = material;
                passData.frustumCorners = frustumCorners;

                passData.fogColor = settings.fogColor;
                passData.fogDensity = settings.fogDensity;
                passData.fogStart = settings.fogStart;
                passData.fogEnd = settings.fogEnd;

                builder.UseTexture(passData.source, AccessFlags.Read);
                builder.UseTexture(passData.depth, AccessFlags.Read);

                builder.SetRenderAttachment(destination, 0, AccessFlags.Write);

                builder.SetRenderFunc((PassData data, RasterGraphContext context) =>
                {
                    data.material.SetMatrix("_FrustumCornersRay", data.frustumCorners);//设置视锥体四角射线矩阵

                    data.material.SetColor("_FogColor", data.fogColor);
                    data.material.SetFloat("_FogDensity", data.fogDensity);
                    data.material.SetFloat("_FogStart", data.fogStart);
                    data.material.SetFloat("_FogEnd", data.fogEnd);

                    Blitter.BlitTexture(
                        context.cmd,
                        data.source,
                        Vector2.one,
                        data.material,
                        0
                    );
                });
            }
            resourceData.cameraColor = destination;
        }
    }
}