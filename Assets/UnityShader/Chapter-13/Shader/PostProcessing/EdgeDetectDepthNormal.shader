Shader "PostProcessing/EdgeDetectDepthNormal"
{
    Properties
    {
        _EdgeOnly ("Edge Only", Range(0, 1)) = 0
        _EdgeColor ("Edge Color", Color) = (0, 0, 0, 1)
        _BackgroundColor ("Background Color", Color) = (1, 1, 1, 1)
        _SampleDistance ("Sample Distance", Float) = 1
        _Sensitivity ("Sensitivity", Vector) = (1, 1, 0, 0)
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
        }

        ZWrite Off//关闭深度写入，确保所有像素都渲染到最终图像中
        ZTest Always//深度测试，确保所有像素都通过测试
        Cull Off//关闭背面剔除，确保所有像素都渲染到最终图像中

        Pass
        {
            Name "EdgeDetectPass"

            HLSLPROGRAM

            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareNormalsTexture.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            float _EdgeOnly;
            float4 _EdgeColor;
            float4 _BackgroundColor;
            float _SampleDistance;
            float4 _Sensitivity;

            half CheckSame(float2 uv1, float2 uv2)
            {
                float depth1 = SampleSceneDepth(uv1);
                float depth2 = SampleSceneDepth(uv2);

                float linearDepth1 = LinearEyeDepth(depth1, _ZBufferParams);//将深度值转换为线性深度值
                float linearDepth2 = LinearEyeDepth(depth2, _ZBufferParams);//将深度值转换为线性深度值

                float3 normal1 = SampleSceneNormals(uv1);
                float3 normal2 = SampleSceneNormals(uv2);

                float3 diffNormal = abs(normal1 - normal2) * _Sensitivity.x;

                half isSameNormal = (diffNormal.x + diffNormal.y + diffNormal.z) < 0.1h;

                float diffDepth = abs(linearDepth1 - linearDepth2) * _Sensitivity.y;

                half isSameDepth = diffDepth < 0.1 * linearDepth1;

                return isSameNormal * isSameDepth ? 1.0h : 0.0h;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                float2 uv = input.texcoord;

                float2 texelSize = 1.0 / _ScreenParams.xy;

                float2 offset = texelSize * _SampleDistance;//采样距离转换为屏幕坐标偏移量

                float2 uv1 = uv + float2(1, 1) * offset;//右上角
                float2 uv2 = uv + float2(-1, -1) * offset;//左下角

                float2 uv3 = uv + float2(-1, 1) * offset;//左上角
                float2 uv4 = uv + float2(1, -1) * offset;//右下角

                half edge = 1.0h;//默认认为当前像素不是边缘

                edge *= CheckSame(uv1, uv2);//检查右上角和左下角是否相同
                edge *= CheckSame(uv3, uv4);//检查左上角和右下角是否相同

                half4 sourceColor = SAMPLE_TEXTURE2D_X(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv
                );

                half4 withEdgeColor = lerp(
                    _EdgeColor,
                    sourceColor,
                    edge
                );

                half4 onlyEdgeColor = lerp(
                    _EdgeColor,
                    _BackgroundColor,
                    edge
                );

                return lerp(
                    withEdgeColor,
                    onlyEdgeColor,
                    _EdgeOnly
                );
            }

            ENDHLSL
        }
    }
}