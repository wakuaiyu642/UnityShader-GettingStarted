Shader "Chapter11/ScrollingBackground"
{
    Properties
    {
        _MainTex("Base Layer (RGB)", 2D) = "white" {}//第一层纹理
        _DetailTex("2nd Layer (RGB)", 2D) = "white" {}//第二层纹理
        _ScrollX("Base layer Scroll Speed", Float) = 1.0//第一层滚动速度
        _Scroll2X("2nd layer Scrll Speed", Float) = 1.0//第二层滚动速度
        _Multiplier("Layer Multiplier", Float) = 1//层乘数，用于调整颜色亮度

    }

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "ScrollingBackground"//渲染名称

            HLSLPROGRAM

            #pragma vertex vert
            #pragma fragment frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            struct Attributes
            {
                float4 positionOS : POSITION;
                float2 uv : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float4 uv : TEXCOORD0;
            };

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);

            TEXTURE2D(_DetailTex);
            SAMPLER(sampler_DetailTex);

            CBUFFER_START(UnityPerMaterial)
                half _Multiplier;
                float4 _MainTex_ST;
                float4 _DetailTex_ST;
                float _ScrollX;
                float _Scroll2X;
            CBUFFER_END

            Varyings vert(Attributes IN)
            {
                Varyings OUT;
                OUT.positionCS = TransformObjectToHClip(IN.positionOS.xyz);

                OUT.uv.xy = TRANSFORM_TEX(IN.uv.xy, _MainTex) + frac(float2(_ScrollX, 0.0) * _Time.y);
                OUT.uv.zw = TRANSFORM_TEX(IN.uv.xy, _DetailTex) + frac(float2(_Scroll2X, 0.0) * _Time.y);

                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                half4 firstLayer = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, IN.uv.xy);
                half4 secondLayer = SAMPLE_TEXTURE2D(_DetailTex, sampler_DetailTex, IN.uv.zw);
                half4 Color = lerp(firstLayer, secondLayer, secondLayer.a);

                Color.rgb *= _Multiplier;

                return Color;
            }
            ENDHLSL
        }
    }
}
