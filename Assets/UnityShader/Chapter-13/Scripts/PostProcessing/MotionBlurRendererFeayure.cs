using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using UnityEngine.Rendering.RenderGraphModule;

public class CameraMotionBlurRendererFeature : ScriptableRendererFeature
{
    CameraMotionBlurRenderPass motionBlurPass;//定义运动模糊渲染pass

    [SerializeField]
    Material motionBlurMaterial;//运动模糊材质

    public override void Create()//初始化运动模糊渲染pass
    {
        motionBlurPass = new CameraMotionBlurRenderPass();//创建运动模糊渲染pass
        motionBlurPass.Setup(motionBlurMaterial);//设置运动模糊渲染pass的材质

        motionBlurPass.renderPassEvent = RenderPassEvent.BeforeRenderingPostProcessing;//设置运动模糊渲染pass在渲染后处理之前执行
    }

    public override void AddRenderPasses(ScriptableRenderer renderer, ref RenderingData renderingData)
    {
        if (!renderingData.cameraData.camera.CompareTag("MainCamera"))//如果当前相机不是主相机
            return;

        renderer.EnqueuePass(motionBlurPass);//将运动模糊渲染pass加入渲染队列
    }

    
    class CameraMotionBlurRenderPass : ScriptableRenderPass
    {
        Matrix4x4 previousViewProjectionMatrix;//上一帧的视图投影矩阵

        Material motionBlurMaterial;//运动模糊材质

        bool isFirstFrame = true;

        Camera lastRenderedCamera;//上一帧渲染用的相机，用于检测相机切换

        public void Setup(Material material)
        {
            motionBlurMaterial = material;

            ConfigureInput(ScriptableRenderPassInput.Depth);

            requiresIntermediateTexture = true;//需要中间纹理，用于存储运动模糊后的结果
        }

        class PassData
        {
            public Material material;
            public Matrix4x4 currentViewProjectionMatrix;//当前相机的视图投影矩阵
            public Matrix4x4 currentViewProjectionInverseMatrix;//当前相机的视图投影矩阵的逆矩阵
            public Matrix4x4 previousViewProjectionMatrix;//上一帧的视图投影矩阵
            public TextureHandle source;//当前帧的颜色纹理
            public TextureHandle depthTexture;//当前帧的深度纹理
            public TextureHandle destination;//运动模糊后的目标颜色纹理
        }

        public override void RecordRenderGraph(RenderGraph renderGraph, ContextContainer frameData)
        {
            if (motionBlurMaterial == null)
                return;

            UniversalCameraData cameraData = frameData.Get<UniversalCameraData>();//获取相机相机数据

            UniversalResourceData resourceData = frameData.Get<UniversalResourceData>();//获取资源数据
            if (resourceData.isActiveTargetBackBuffer)
                return;

            TextureHandle source = resourceData.activeColorTexture;//获取当前帧的颜色纹理
            TextureHandle depthTexture = resourceData.cameraDepthTexture;//获取当前帧的深度纹理

            TextureDesc destinationDesc = renderGraph.GetTextureDesc(source);//获取当前帧的颜色纹理的描述
            destinationDesc.name = "Camera Motion Blur Destination";//设置当前帧的颜色纹理的名称
            destinationDesc.clearBuffer = false;//全屏 blit 会写满整张图，不需要清屏（必须在 CreateTexture 之前设置才生效）

            TextureHandle destination = renderGraph.CreateTexture(destinationDesc);//创建当前帧的颜色纹理

            // 深度重建必须用 GPU 投影矩阵：
            // camera.projectionMatrix（GetProjectionMatrix() 返回的）是 GL 约定 —— z 在 [-1,1]、未做平台 Y 翻转；
            // 而 SampleSceneDepth 读到的 device depth 是 reversed-Z（0..1，近处=1）。
            // 两者混用会让所有深度塌缩到 2*n*f/(n+f) 附近（本项目 near=0.3/far=20 → 0.59m），速度场整体失真。
            // true 表示渲染到中间纹理（BottomLeft），与 _CameraDepthTexture 的 UV 原点保持一致。
            Matrix4x4 gpuProjectionMatrix = GL.GetGPUProjectionMatrix(cameraData.GetProjectionMatrix(), true);

            Matrix4x4 currentViewProjectionMatrix = gpuProjectionMatrix * cameraData.GetViewMatrix();//当前相机的视图投影矩阵（GPU 版）

            Matrix4x4 currentViewProjectionInverseMatrix = currentViewProjectionMatrix.inverse;

            // 第一帧，或相机被换掉（切场景/换相机）时，上一帧矩阵不可信，先对齐到当前帧，避免第一帧炸开
            if (isFirstFrame || cameraData.camera != lastRenderedCamera)
            {
                previousViewProjectionMatrix = currentViewProjectionMatrix;
                isFirstFrame = false;
                lastRenderedCamera = cameraData.camera;
            }

            //暂存上一帧的视图投影矩阵
            Matrix4x4 lastFrameViewProjectionMatrix = previousViewProjectionMatrix;

            using (var builder = renderGraph.AddRasterRenderPass<PassData>("Camera Motion Blur", out var passData))
            {
                passData.material = motionBlurMaterial;//设置运动模糊材质
                passData.currentViewProjectionMatrix = currentViewProjectionMatrix;//设置当前相机的视图投影矩阵
                passData.currentViewProjectionInverseMatrix = currentViewProjectionInverseMatrix;//设置当前相机的视图投影矩阵的逆矩阵
                passData.previousViewProjectionMatrix = lastFrameViewProjectionMatrix;//设置上一帧的视图投影矩阵

                passData.source = source;//设置当前帧的颜色纹理
                passData.depthTexture = depthTexture;//设置当前帧的深度纹理
                passData.destination = destination;//设置运动模糊后的目标颜色纹理

                builder.UseTexture(source, AccessFlags.Read);//使用当前帧的颜色纹理
                builder.UseTexture(depthTexture, AccessFlags.Read);//使用当前帧的深度纹理

                builder.SetRenderAttachment(destination, 0, AccessFlags.Write);//设置当前帧的颜色纹理的附件为写入
                
                builder.AllowGlobalStateModification(true);

                //告诉RenderGraph如何渲染
                builder.SetRenderFunc((PassData data, RasterGraphContext context) => 
                {
                    RasterCommandBuffer cmd = context.cmd;//获取命令缓冲区

                    cmd.SetGlobalMatrix("_CurrentViewProjectionMatrix", data.currentViewProjectionMatrix);//设置当前相机的视图投影矩阵
                    cmd.SetGlobalMatrix("_CurrentViewProjectionInverseMatrix", data.currentViewProjectionInverseMatrix);//设置当前相机的视图投影矩阵的逆矩阵
                    cmd.SetGlobalMatrix("_PreviousViewProjectionMatrix", data.previousViewProjectionMatrix);//设置上一帧的视图投影矩阵
                    cmd.SetGlobalTexture("_CameraDepthTexture", data.depthTexture);//设置当前帧的深度纹理

                    // 使用材质执行全屏绘制
                    Blitter.BlitTexture(
                        cmd,
                        data.source,
                        new Vector4(1, 1, 0, 0),
                        data.material,
                        0
                    );
                });
            }

            // 将运动模糊后的纹理设置为后续渲染流程使用的相机颜色纹理
            resourceData.cameraColor = destination; 

            //当前帧保存起来，供下一帧使用
            previousViewProjectionMatrix = currentViewProjectionMatrix;


        }
    }
}
