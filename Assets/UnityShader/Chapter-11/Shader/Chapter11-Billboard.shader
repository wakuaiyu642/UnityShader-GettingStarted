Shader "Chapter11/Billboard"
{
    Properties
    {
        _MainTex("Main Tex", 2D) = "white"{}
        _Color("Color", Color) = (1,1,1,1)
        _VerticalBillboarding("Vertical Billboarding", Range(0,1)) = 1
    }

    SubShader
    {
        Tags 
        { 
            "RenderType" = "Opaque"
            "RenderPipeline" = "UniversalPipeline"
            "Queue" = "Transparent"
            "DisableBatching" = "True"//
        }

        Pass
        {
            Name "Billboard"

            ZWrite Off
            Blend SrcAlpha OneMinusSrcAlpha
            Cull Off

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
                float2 uv : TEXCOORD0;
            };

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);

            CBUFFER_START(UnityPerMaterial)
                half4 _Color;
                float4 _MainTex_ST;
                float _VerticalBillboarding;
            CBUFFER_END

            Varyings vert(Attributes IN)
            {
                Varyings OUT;
                float3  center =float3(0,0,0);                                        //中心位置
                float3 viewer = TransformWorldToObject(GetCameraPositionWS());   //相机位置
                float3 normalDir = viewer - center;                             //相机指向中心的方向向量

                normalDir.y = normalDir.y * _VerticalBillboarding;              
                normalDir = normalize(normalDir);                                //归一化

                float3 upDir = abs(normalDir.y) > 0.999 ? float3(0,0,1) : float3(0,1,0);
                float3 rightDir = normalize(cross(upDir, normalDir));
                upDir = normalize(cross(normalDir, rightDir));

                //计算新顶点位置
                float3 centerOffs = IN.positionOS.xyz - center;
                float3 localPos = center + rightDir * centerOffs.x + upDir * centerOffs.y + normalDir * centerOffs.z;
                OUT.positionCS = TransformObjectToHClip(localPos.xyz);
                OUT.uv = IN.uv;

                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                half4 color = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, IN.uv);
                color.rgb *= _Color.rgb;
                return color;  
            }
            ENDHLSL
        }
    }
}
