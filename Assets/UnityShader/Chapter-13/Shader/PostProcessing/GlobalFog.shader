
Shader "PostProcessing/GlobalFog"
{
    Properties
    {
        _FogColor ("Fog Color", Color) = (0.5, 0.5, 0.5, 1)//雾颜色
        _FogDensity ("Fog Density", Float) = 1
        _FogStart ("Fog Start", Float) = 0
        _FogEnd ("Fog End", Float) = 10
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
        }

        Pass
        {
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM

            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"

            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            float4x4 _FrustumCornersRay;

            float4 _FogColor;
            float _FogDensity;
            float _FogStart;
            float _FogEnd;

            half4 Frag(Varyings input) : SV_Target
            {
                float2 uv = input.texcoord;

                // 1. 根据屏幕 UV 插值得到当前像素的射线
                float3 bottomRay = lerp(
                    _FrustumCornersRay[0].xyz,
                    _FrustumCornersRay[1].xyz,
                    uv.x
                );

                float3 topRay = lerp(
                    _FrustumCornersRay[3].xyz,
                    _FrustumCornersRay[2].xyz,
                    uv.x
                );

                float3 interpolatedRay = lerp(
                    bottomRay,
                    topRay,
                    uv.y
                );

                // 2. 采样深度纹理
                float rawDepth = SampleSceneDepth(uv);

                // 3. 转换为视角空间线性深度
                float linearDepth = LinearEyeDepth(
                    rawDepth,
                    _ZBufferParams
                );

                // 4. 重建世界坐标
                float3 worldPos =
                    _WorldSpaceCameraPos +
                    linearDepth * interpolatedRay;

                // 5. 计算高度雾系数
                float fogFactor =
                    (_FogEnd - worldPos.y) /
                    (_FogEnd - _FogStart);

                fogFactor = saturate(
                    fogFactor * _FogDensity
                );

                // 6. 获取原始颜色
                half4 finalColor =
                    FragBlit(input, sampler_LinearClamp);

                // 7. 混合雾颜色
                finalColor.rgb = lerp(
                    finalColor.rgb,
                    _FogColor.rgb,
                    fogFactor
                );

                return finalColor;
            }

            ENDHLSL
        }
    }
}
