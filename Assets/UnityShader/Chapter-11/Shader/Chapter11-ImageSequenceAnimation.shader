Shader "Chapter11/ImageSequenceAnimation"
{
    Properties
    {
        _Color("Color", Color) = (1, 1, 1, 1)
        _MainTex("Main Tex", 2D) = "white" {}
        _HorizontalAmount("Horizontal Amount水平数量", Float) = 4
        _VerticalAmount("Vertical Amount垂直数量", Float) = 4
        _Speed("Speed", Range(1, 100)) = 30
    }

    SubShader
    {
        Tags 
        { 
            "RenderType" = "Transparent"//透明渲染类型
            "RenderPipeline" = "UniversalPipeline"//通用渲染管线
            "Queue" = "Transparent"//透明队列
        }

        Pass
        {
            Name "ImageSequenceAnimation"

            Tags {"LightMode" = "UniversalForward"}//通用前向渲染模式

            ZWrite off//关闭深度写入
            Cull Off//关闭背面剔除
            Blend SrcAlpha oneMinusSrcAlpha//开启透明混合

            HLSLPROGRAM

            #pragma vertex vert
            #pragma fragment frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);

            CBUFFER_START(UnityPerMaterial)
                float4 _Color;
                float4 _MainTex_ST;

                float _HorizontalAmount;
                float _VerticalAmount;
                float _Speed;
            CBUFFER_END

            struct Attributes
            {
                float4 positionOS : POSITION;
                float2 uv : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv : TEXCOORD0;
            };

            

            Varyings vert(Attributes IN)
            {
                Varyings OUT;
                OUT.positionCS = TransformObjectToHClip(IN.positionOS.xyz);
                OUT.uv = TRANSFORM_TEX(IN.uv, _MainTex);
                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                float totalFrames = _HorizontalAmount * _VerticalAmount;
                float frameIndex = floor(fmod(floor(_Time.y * _Speed), totalFrames));

                float row = floor(frameIndex / _HorizontalAmount);
                float column = frameIndex - row * _HorizontalAmount;

                float2 uv = IN.uv + float2(column, -row);

                uv.x /= _HorizontalAmount;
                uv.y /= _VerticalAmount;

                half4 color = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);

                color *= _Color;

                return color;
            }
            ENDHLSL
        }
    }
}
