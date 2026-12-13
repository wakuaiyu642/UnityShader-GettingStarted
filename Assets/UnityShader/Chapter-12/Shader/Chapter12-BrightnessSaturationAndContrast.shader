Shader "Chapter12/BrightnessSaturationAndContrast"
{
    Properties
    {
        _Brightness("Brightness", Range(0, 3)) = 1
        _Saturation("Saturation", Range(0, 3)) = 1
        _Contrast("Contrast", Range(0, 3)) = 1
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
            "RenderType" = "Opaque"
        }
        ZTest Always
        ZWrite Off
        Cull Off

        Pass
        {

            Name "BrightnessSaturationAndContrast"

            HLSLPROGRAM

            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            CBUFFER_START(UnityPerMaterial)
                float _Brightness;
                float _Saturation;
                float _Contrast;
            CBUFFER_END

            float4 Frag(Varyings IN) : SV_Target
            {  
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN)

                float2 uv = IN.texcoord.xy;

                float4 renderTex = SAMPLE_TEXTURE2D_X_LOD(_BlitTexture, sampler_LinearClamp, uv, _BlitMipLevel);

                // 亮度
                half3 finalColor = renderTex.rgb * _Brightness;

                // 饱和度
                half luminance = 0.2125 * renderTex.r + 0.7154 * renderTex.g + 0.0721 * renderTex.b;
                half3 luminanceColor = half3(luminance, luminance, luminance);
                finalColor = lerp(luminanceColor, finalColor, _Saturation);

                // 对比度
                half3 avgColor = half3(0.5, 0.5, 0.5);
                finalColor = lerp(avgColor, finalColor, _Contrast);

                return half4(finalColor, renderTex.a);
            }
            ENDHLSL
        }
    }
    
}