using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.RenderGraphModule;
using UnityEngine.Rendering.Universal;

//ScriptableRendererFeature 是 URP 提供的扩展入口。继承它，意味着我们可以向 URP 的渲染流程中添加自己的渲染功能。
public class MotionBlurRendererFeature : ScriptableRendererFeature
{
    MotionBlurRenderPass motionBlurPass;

    [SerializeField]
    private Material motionBlurMaterial;

    //当 Renderer Feature 创建或配置时调用。通常在这里创建 Render Pass、初始化材质等
    public override void Create()
    {   
        motionBlurPass?.Dispose();
        motionBlurPass = new MotionBlurRenderPass(motionBlurMaterial);
    }
    //通常每次相机执行渲染流程时都会调用，因此一般可以理解为每帧调用一次（多台相机可能调用多次）
    public override void AddRenderPasses(ScriptableRenderer renderer, ref RenderingData renderData)
    {
        if(motionBlurMaterial == null)
        {
            return;
        }

        //EnqueuePass 可以理解为把 Pass 放进 URP 的渲染队列，等待执行
        renderer.EnqueuePass(motionBlurPass);
    }

    protected override void Dispose(bool disposing)
    {
        motionBlurPass?.Dispose();
    }

}

class MotionBlurRenderPass : ScriptableRenderPass
{
    private RTHandle accumulationTextureA;
    private RTHandle accumulationTextureB;

    private bool lastFrameWasA = true;//上一帧是否是A纹理
    private bool isInitializationScheduled = false;//是否初始化了累积纹理

    private Material motionBlurMaterial;

    public MotionBlurRenderPass(Material material)
    {
        motionBlurMaterial = material;

        renderPassEvent = RenderPassEvent.AfterRenderingPostProcessing;
    }

    public void Dispose()
    {
        accumulationTextureA?.Release();
        accumulationTextureB?.Release();
    }

    class PassData
    {
        public TextureHandle source;
        public TextureHandle accumulationA;
        public TextureHandle accumulationB;
        public Material motionBlurMaterial;
        public TextureHandle historyTexture;
    }

    class CopyPassData
    {
        public TextureHandle source;
    }

    public override void RecordRenderGraph(RenderGraph renderGraph, ContextContainer frameData)
    {
        UniversalCameraData cameraData = frameData.Get<UniversalCameraData>();//从当前帧数据中获取相机数据
        if (!cameraData.camera.CompareTag("MainCamera"))
        {
            return;
        }

        RenderTextureDescriptor descriptor = cameraData.cameraTargetDescriptor;//获取描述纹理规格的数据
        
        UniversalResourceData resourceData = frameData.Get<UniversalResourceData>();//从当前帧数据中获取资源数据
        TextureHandle source = resourceData.activeColorTexture;//获取当前帧的颜色纹理

        //累积纹理只是用来保存每帧混合后的颜色结果
        descriptor.depthBufferBits = 0;//不需要深度信息
        descriptor.msaaSamples = 1;//不需要多重采样抗锯齿，1是每个像素一个采样点，2是每个像素两个采样点，4是每个像素四个采样点
        descriptor.useMipMap = false;//不需要生成 mip 映射
        descriptor.autoGenerateMips = false;//不需要自动生成 mip 映射
        
        //如果不存在，就分配新的累积纹理或者尺寸配置发生变化，就从新分配。两个AB累计纹理
        //AB交替读取和写入
        //ReAllocateIfNeeded会返回一个bool值，表示是否分配了新的纹理A
        bool reallocatedA = RenderingUtils.ReAllocateIfNeeded(
            ref accumulationTextureA, 
            descriptor, 
            FilterMode.Bilinear, 
            TextureWrapMode.Clamp, 
            name: "_AccumulationTexture"
            );

        //ReAllocateIfNeeded会返回一个bool值，表示是否分配了新的纹理B
        bool reallocatedB = RenderingUtils.ReAllocateIfNeeded(
            ref accumulationTextureB,
            descriptor,
            FilterMode.Bilinear,
            TextureWrapMode.Clamp,
            name: "_AccumulationTextureB"
        );

        if(reallocatedA || reallocatedB)
        {
            isInitializationScheduled = false;
            lastFrameWasA = true;
        }

        TextureHandle accumulationA = renderGraph.ImportTexture(accumulationTextureA);//导入累积纹理
        TextureHandle accumulationB = renderGraph.ImportTexture(accumulationTextureB);//导入累积纹理B

        if (!isInitializationScheduled)
        {
            // 第一帧没有历史画面，先把当前画面拷贝进累积纹理 A
            using (var builder = renderGraph.AddRasterRenderPass<CopyPassData>(
                "Init Accumulation", out var copyData))
            {
                copyData.source = source;

                builder.UseTexture(source, AccessFlags.Read);
                builder.SetRenderAttachment(accumulationA, 0);

                builder.SetRenderFunc((CopyPassData data, RasterGraphContext ctx) =>
                {
                    Blitter.BlitTexture(
                        ctx.cmd,
                        data.source,
                        new Vector4(1, 1, 0, 0),
                        0,
                        false
                    );
                });
            }

            isInitializationScheduled = true;
        }
        else
        {
            TextureHandle output;
            
            using (var builder = renderGraph.AddRasterRenderPass<PassData>("Motion Blur", out var passData))
            {

                passData.source = source;
                passData.accumulationA = accumulationA;
                passData.accumulationB = accumulationB;
                passData.motionBlurMaterial = motionBlurMaterial;

                if (lastFrameWasA)//检测上一帧是否是写入A纹理
                {
                    //上一帧写入的是A,那就混合A
                    builder.UseTexture(passData.source);
                    builder.UseTexture(passData.accumulationA);

                    builder.SetRenderAttachment(passData.accumulationB, 0);
                    output = accumulationB;
                    
                    passData.historyTexture = accumulationA;
                }
                else
                {
                    //上一帧写入的是B,那就混合B
                    builder.UseTexture(passData.source);
                    builder.UseTexture(passData.accumulationB);

                    builder.SetRenderAttachment(passData.accumulationA, 0);
                    output = accumulationA;

                    passData.historyTexture = accumulationB;
                }

                builder.AllowGlobalStateModification(true);

                builder.SetRenderFunc((PassData data, RasterGraphContext context) =>
                {
                    context.cmd.SetGlobalTexture("_HistoryTexture", data.historyTexture);

                    Blitter.BlitTexture(
                        context.cmd,
                        data.source,
                        Vector2.one,
                        data.motionBlurMaterial,
                        0
                    );

                    lastFrameWasA = !lastFrameWasA;
                });
            }
            resourceData.cameraColor = output;
            
        }

    }


}
