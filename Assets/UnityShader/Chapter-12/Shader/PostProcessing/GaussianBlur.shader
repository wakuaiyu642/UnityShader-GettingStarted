Shader "PostProcessing/GaussianBlur"
{
    Properties
    {
        _BlurSize ("Blur Size", Range(0.2, 3.0)) = 1.0//采样点之间的间隔
    }

    SubShader
    {
        Tags 
        { 
            "RenderType" = "Opaque" 
            "RenderPipeline" = "UniversalPipeline" 
        }
        ZTest Always
        ZWrite Off
        Cull Off

        HLSLINCLUDE
        
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
        #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

        CBUFFER_START(UnityPerMaterial)
            float _BlurSize;
        CBUFFER_END

        half3 GaussianBlur(float2 uv, float2 offset)
        {
            // 高斯模糊权重
            const half weight0 = 0.4026;
            const half weight1 = 0.2442;
            const half weight2 = 0.0545;

            //
            half3 sum = SAMPLE_TEXTURE2D_X_LOD(_BlitTexture, sampler_LinearClamp, uv, _BlitMipLevel).rgb * weight0;

            sum += SAMPLE_TEXTURE2D_X_LOD(_BlitTexture, sampler_LinearClamp, uv + offset, _BlitMipLevel).rgb * weight1;
            sum += SAMPLE_TEXTURE2D_X_LOD(_BlitTexture, sampler_LinearClamp, uv - offset, _BlitMipLevel).rgb * weight1;

            sum += SAMPLE_TEXTURE2D_X_LOD(_BlitTexture, sampler_LinearClamp, uv + offset * 2, _BlitMipLevel).rgb * weight2;
            sum += SAMPLE_TEXTURE2D_X_LOD(_BlitTexture, sampler_LinearClamp, uv - offset * 2, _BlitMipLevel).rgb * weight2;

            return sum;
            
        }

        // 垂直模糊Fragment
        half4 FragVertical(Varyings IN) : SV_Target
        {
            UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

            float2 uv = IN.texcoord;

            float2 texelSize = _BlitTexture_TexelSize.xy;

            float2 offset = float2(0.0, texelSize.y * _BlurSize);

            half3 color = GaussianBlur(uv, offset);

            return half4(color, 1.0);
        }

        half4 FragHorizontal(Varyings IN) : SV_Target
        {
            UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(IN);

            float2 uv = IN.texcoord;

            float2 texelSize = _BlitTexture_TexelSize.xy;

            float2 offset = float2(texelSize.x * _BlurSize, 0.0);

            half3 color = GaussianBlur(uv, offset);

            return half4(color, 1.0);
        }
        ENDHLSL

        // 垂直模糊Pass
        Pass
        {
            Name "gaussian blur vertical"

            HLSLPROGRAM

            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment FragVertical

            ENDHLSL
        }

        // 水平模糊Pass
        Pass
        {
            Name "gaussian blur horizontal"

            HLSLPROGRAM

            #pragma target 3.5
            #pragma vertex Vert
            #pragma fragment FragHorizontal

            ENDHLSL
        }
    }
}
