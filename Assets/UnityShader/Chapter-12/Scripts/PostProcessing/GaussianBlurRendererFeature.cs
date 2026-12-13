using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using UnityEngine.Rendering.RenderGraphModule;
using UnityEngine.Rendering.RenderGraphModule.Util;
using System.Security.Permissions;
using System;

public class GaussianBlurRendererFeature : ScriptableRendererFeature
{
    // 高斯模糊材质，用于渲染高斯模糊效果
    [Header("Gaussian Blur")]
    [SerializeField]
    private Material blurMaterial;// 高斯模糊材质，用于渲染高斯模糊效果

    // 降采样，用于控制模糊的强度
    [Header("Down Sample")]

    [Range(1, 8)]
    [SerializeField]
    private int downSample = 2;// 下采样因子，用于控制模糊的强度

    // 模糊的迭代次数，用于控制模糊的强度
    [Header("Iterations")]

    [Range(0, 4)]
    [SerializeField]
    private int iterations = 3;

    [Range(0.2f, 3.0f)]
    [SerializeField]
    private float blurSpread = 0.6f;// 模糊扩散

    [SerializeField]
    private RenderPassEvent injectionPoint = RenderPassEvent.AfterRenderingPostProcessing;//在urp后处理之后插入

    private GaussianBlurRenderPass blurPass;

    //
    public override void Create()
    {
        blurPass = new GaussianBlurRenderPass();
         blurPass.renderPassEvent = injectionPoint;
    }

    public override void AddRenderPasses(ScriptableRenderer renderer, ref RenderingData renderingData)
    {
        if (blurMaterial == null)
        {
            return;
        }

        blurPass.Setup(blurMaterial, downSample, iterations, blurSpread);// 设置材质，降采样因子，模糊的迭代次数，模糊扩散

        renderer.EnqueuePass(blurPass);// 把 Render Pass 放进 URP 的渲染流程
    }
}

internal class GaussianBlurRenderPass : ScriptableRenderPass
{
    private Material blurMaterial;
    private int downSample;
    private int iterations;
    private float blurSpread;


    public void Setup(Material material, int sample, int iterationsCount, float blurSpread)
    {
        blurMaterial = material;//

        downSample = Mathf.Clamp(sample, 1, 8);// 下采样因子，用于控制模糊的强度

        iterations = Mathf.Clamp(iterationsCount, 0, 4);// 模糊的迭代次数，用于控制模糊的强度

        blurSpread = blurSpread;// 模糊扩散，用于控制模糊的强度


        requiresIntermediateTexture = true;// 需要中间纹理
    }

    public override void RecordRenderGraph(RenderGraph renderGraph, ContextContainer frameData)
    {
        UniversalResourceData resourceData = frameData.Get<UniversalResourceData>();

        if (resourceData.isActiveTargetBackBuffer)
        {
            Debug.LogWarning(
                "Gaussian Blur requires an intermediate color texture"
            );
            return;
        }

        TextureHandle source = resourceData.activeColorTexture;

                
        // 1. 创建低分辨率纹理描述
        var desc = renderGraph.GetTextureDesc(source);

        desc.width = Mathf.Max(1, desc.width / downSample);
        desc.height = Mathf.Max(1, desc.height / downSample);

        desc.depthBufferBits = 0;
        desc.msaaSamples = MSAASamples.None;
        desc.filterMode = FilterMode.Bilinear;
        desc.clearBuffer = false;

        // 2. 创建两张 Ping-Pong 纹理
        desc.name = "GaussianBlur_Buffer0";
        TextureHandle buffer0 = renderGraph.CreateTexture(desc);

        desc.name = "GaussianBlur_Buffer1";
        TextureHandle buffer1 = renderGraph.CreateTexture(desc);

        // 3. 先将原始画面降采样，存入 buffer0
        renderGraph.AddBlitPass(
            new RenderGraphUtils.BlitMaterialParameters(
                source,
                buffer0,
                blurMaterial,
                0
            ),
            passName: "Gaussian Blur - Downsample"
        );

        // 4. 循环执行高斯模糊
        for (int i = 0; i < iterations; i++)
        {
            // 本轮 BlurSize
            float currentBlurSize = 1.0f + i * blurSpread;

            // 独立参数块，避免 Render Graph 延迟执行时参数被覆盖
            var verticalProperties = new MaterialPropertyBlock();
            verticalProperties.SetFloat("_BlurSize", currentBlurSize);

            // 竖直模糊：buffer0 -> buffer1
            var verticalBlit =
                new RenderGraphUtils.BlitMaterialParameters(
                    buffer0,
                    buffer1,
                    blurMaterial,
                    0,
                    verticalProperties
                );

            renderGraph.AddBlitPass(
                verticalBlit,
                passName: $"Gaussian Blur - Vertical {i}"
            );

            // 水平模糊使用独立参数块
            var horizontalProperties = new MaterialPropertyBlock();
            horizontalProperties.SetFloat("_BlurSize", currentBlurSize);

            // 水平模糊：buffer1 -> buffer0
            var horizontalBlit =
                new RenderGraphUtils.BlitMaterialParameters(
                    buffer1,
                    buffer0,
                    blurMaterial,
                    1,
                    horizontalProperties
                );

            renderGraph.AddBlitPass(
                horizontalBlit,
                passName: $"Gaussian Blur - Horizontal {i}"
            );
        }

        // 5. 将最终结果输出到原始分辨率的摄像机颜色纹理
        var outputBlit =
            new RenderGraphUtils.BlitMaterialParameters(
                buffer0,
                source,
                blurMaterial,
                0
            );

        renderGraph.AddBlitPass(
            outputBlit,
            passName: "Gaussian Blur - Final Output"
        );

        resourceData.cameraColor = source;
    }
}
