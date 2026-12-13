
Shader "PostProcessing/MotionBlur"
{
    Properties
    {
        _HistoryWeight ("History Weight", Range(0, 0.99)) = 0.85
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
        }

        Pass
        {
            ZTest Always
            ZWrite Off
            Cull Off

            HLSLPROGRAM

            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            // 历史累积纹理
            TEXTURE2D_X(_HistoryTexture);

            // 历史画面权重
            float _HistoryWeight;

            half4 Frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

                float2 uv = input.texcoord;

                // 采样当前帧
                half4 currentColor = SAMPLE_TEXTURE2D_X(
                    _BlitTexture,
                    sampler_LinearClamp,
                    uv
                );

                // 采样上一帧的累积结果
                half4 historyColor = SAMPLE_TEXTURE2D_X(
                    _HistoryTexture,
                    sampler_LinearClamp,
                    uv
                );

                // 混合当前帧与历史帧
                half4 finalColor = lerp(
                    currentColor,
                    historyColor,
                    _HistoryWeight
                );

                return finalColor;
            }

            ENDHLSL
        }
    }
}
