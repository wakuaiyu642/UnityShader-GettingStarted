Shader "PostProcessing/Bloom"
{
    Properties
    {
        _LuminanceThreshold ("Luminance Threshold", Range(0, 4)) = 0.6//亮度阈值，用于筛选高亮像素
        _BlurSize ("Blur Size", Range(0.2, 3)) = 1.0//采样点之间的间隔
        _BloomIntensity ("Bloom Intensity", Range(0, 3)) = 1.0//Bloom强度
        _BloomTex ("Bloom Texture", 2D) = "black" {}//Bloom纹理
    }

    SubShader
    {
        Tags {"RenderPipeline" = "UniversalPipeline"}

        ZTest Always
        ZWrite Off//关闭深度写入
        Cull Off

        HLSLINCLUDE

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            TEXTURE2D(_BloomTex);
            SAMPLER(sampler_BloomTex);

            CBUFFER_START(UnityPerMaterial)
                float _LuminanceThreshold;
                float _BlurSize;
                float _BloomIntensity;
                float4 _BloomTex_TexelSize;
            CBUFFER_END


            //计算亮度
            half Luminance(half3 color)
            {
                return dot(color, half3(0.2125, 0.7154, 0.0721));//dot点积计算亮度值
            }

            //提取亮部
            half4 FragExtractBright(Varyings IN) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                half4 color = SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    IN.texcoord,
                    _BlitMipLevel
                );

                half luminance = Luminance(color.rgb);

                half brightness = saturate(luminance - _LuminanceThreshold);

                return half4(color.rgb * brightness, color.a);
            }

            //高斯模糊
            half3 GaussianBlur (float2 uv, float2 offset)
            {
                const half weight0 = 0.4026;
                const half weight1 = 0.2442;
                const half weight2 = 0.0545;

                half3 sum = SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv,
                    _BlitMipLevel
                ).rgb * weight0;

                sum += SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv + offset,
                    _BlitMipLevel
                ).rgb * weight1;
                sum += SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv - offset,
                    _BlitMipLevel
                ).rgb * weight1;

                sum += SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv + offset * 2,
                    _BlitMipLevel
                ).rgb * weight2;
                sum += SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv - offset * 2,
                    _BlitMipLevel
                ).rgb * weight2;

                return sum;
            }

            //竖直模糊
            half4 FragVertical(Varyings IN) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                float2 texelSize = _BlitTexture_TexelSize.xy;
                float2 offset = float2(0.0, texelSize.y * _BlurSize);

                return half4(GaussianBlur(IN.texcoord, offset), 1.0);
            }

            //水平模糊
            half4 FragHorizontal(Varyings IN) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                float2 texelSize = _BlitTexture_TexelSize.xy;
                float2 offset = float2(texelSize.x * _BlurSize, 0.0);

                return half4(GaussianBlur(IN.texcoord, offset), 1.0);

            }
            
            //最终混合（加色叠加：结果 = 原图 + 光晕）
            half4 FragBloom(Varyings IN) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

                half4 bloom = SAMPLE_TEXTURE2D_X_LOD(
                    _BlitTexture,
                    sampler_LinearClamp,
                    IN.texcoord,
                    _BlitMipLevel
                );// 采样模糊后的亮部纹理

                // 只输出光晕，原色由 Blend One One 保留在目标里
                return half4(bloom.rgb * _BloomIntensity, 0.0);
            }

        ENDHLSL

        //Pass 0 FragExtractBright 提取亮部
               Pass
        {
            Name "EXTRAC_BRIGHT"

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment FragExtractBright
            ENDHLSL
        }

        //Pass 1 FragVertical 竖直模糊
        Pass
        {
            Name "GAUSSIAN_BLUR_VERTICAL"

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment FragVertical
            ENDHLSL
        }

        //Pass 2 FragHorizontal 水平模糊
        Pass
        {
            Name "GAUSSIAN_BLUR_HRIZONTAL"

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment FragHorizontal
            ENDHLSL
        }

        //Pass 3 FragBloom 最终混合
        Pass
        {
            Name "BLOOM_COMPOSITE"
            Blend One One//加色混合：把光晕叠加到已有画面颜色上

            HLSLPROGRAM
            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment FragBloom
            ENDHLSL
        }
    }


}