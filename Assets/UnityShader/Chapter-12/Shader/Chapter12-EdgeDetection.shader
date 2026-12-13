Shader "Custom/Chapter12-EdgeDetection"
{
    Properties
    {
        _EdgeOnly("EdgeOnly", Range(0, 1)) = 0
        _EdgeColor("EdgeColor", Color) = (0, 0, 0, 1)
        _BackgroundColor("BackgroundColor", Color) = (1, 1, 1, 1)
    }

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }
         
        ZTest Always
        ZWrite Off
        Cull Off

        Pass
        {
            Name "EdgeDetection"

            HLSLPROGRAM

            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            CBUFFER_START(UnityPerMaterial)
                float _EdgeOnly;
                float4 _EdgeColor;
                float4 _BackgroundColor;
            CBUFFER_END

            half Luminance(half4 color)
            {
                return 0.2125 * color.r + 0.7154 * color.g + 0.0721 * color.b;
            }

            half Sobel(float2 uv)
            {
                // Sobel算子的核
                // 水平方向的梯度
                const half Gx[9] = 
                {
                    -1, -2, -1,
                    0, 0, 0,
                    1, 2, 1
                };
                // 垂直方向的梯度
                const half Gy[9] =
                {
                    -1, 0, 1,
                    -2, 0, 2,
                    -1, 0, 1
                };

                // 九个位置的偏移量
                const float2 offsets[9] =
                {
                    float2(-1, -1), float2(0, -1), float2(1, -1),

                    float2(-1, 0), float2(0, 0), float2(1, 0),

                    float2(-1, 1), float2(0, 1), float2(1, 1)
                };

                half edgeX = 0;
                half edgeY = 0;

                [unroll]
                for (int it = 0; it <9; it++)
                {
                    float2 samplerUV = uv + offsets[it] * _BlitTexture_TexelSize.xy;

                    half4 texColor = SAMPLE_TEXTURE2D_X_LOD(
                        _BlitTexture,
                        sampler_LinearClamp,
                        samplerUV,
                        _BlitMipLevel

                    );

                    half texLum = Luminance(texColor);

                    edgeX += texLum * Gx[it];
                    edgeY += texLum * Gy[it];
                }
                
                // 计算梯度的绝对值
                half edge = 1 - abs(edgeX) - abs(edgeY);

                return edge;
            }

            half4 Frag(Varyings IN) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                float2 uv = IN.texcoord;

                half edge = Sobel(uv);// 计算Sobel算子的梯度值

                //采样原图的颜色
                half4 originalColor = SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv,
                    _BlitMipLevel
                );

                //模式一：在原图上绘制边缘颜色
                half4 withEdgeColor = lerp(
                    _EdgeColor,
                    originalColor,
                    edge
                );

                //模式二：只绘制边缘颜色
                half4 onlyEdgeColor = lerp(
                    _EdgeColor,
                    _BackgroundColor,
                    edge
                );

                // 在两种显示模式之间切换，1为模式一，0为模式二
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
