Shader "Chapter10/Reflection"
{
    Properties
    {
        _Color ("Color", Color) = (1,1,1,1)
        _ReflectColor ("Reflect Color", Color) = (1,1,1,1)   // 反射颜色
        _ReflectAmount ("Reflect Amount", Range(0, 1)) = 1    // 反射强度
        _Cubemap ("Reflection Cubmap", Cube) = "_Skybox" {}
    }

    SubShader
    {
        Tags{"RenderType" = "Opaque" "UniversalRenderPipeline" = "UniversalPipeline"}

        



        Pass
        {
            Tags{"LightMode" = "UniversalForward"}

            Name "Reflection"

            HLSLPROGRAM

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            #pragma vertex vert
            #pragma fragment frag

            CBUFFER_START(UnityPerMaterial)
                float4 _Color;
                float4 _ReflectColor;
                float _ReflectAmount;
            CBUFFER_END

            samplerCUBE _Cubemap;

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                float3 worldViewDir : TEXCOORD1;
                float3 normalWS : TEXCOORD2;
                float3 worldReflect : TEXCOORD3;
            };

            Varyings vert(Attributes IN)
            {
                Varyings OUT = (Varyings)0;
                
                VertexPositionInputs positionInputs = GetVertexPositionInputs(IN.positionOS.xyz);
                OUT.positionCS = positionInputs.positionCS;
                OUT.positionWS = positionInputs.positionWS;

                VertexNormalInputs normalInputs = GetVertexNormalInputs(IN.normalOS);
                OUT.normalWS = normalInputs.normalWS;


                OUT.worldViewDir = normalize(GetWorldSpaceViewDir(positionInputs.positionWS));//从表面指向相机的方向并归一化

                OUT.worldReflect = reflect(-OUT.worldViewDir,normalInputs.normalWS);//计算世界空间反射方向

                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                half3 normalWS = normalize(IN.normalWS);
                half3 worldViewDir = normalize(IN.worldViewDir);

                Light mainLight = GetMainLight();
                half3 lightDir = normalize(mainLight.direction);//获取主光源方向并归一化

                half3 reflectDir = normalize(IN.worldReflect);//获取世界空间反射方向并归一化

                half Atten = mainLight.distanceAttenuation * mainLight.shadowAttenuation;//计算主光源衰减

                
                // 计算环境光
                half3 ambient = SampleSH(normalWS) * _Color.rgb * 0.03;//计算环境光并乘以颜色

                // 计算漫反射
                half3 diffuse = mainLight.color.rgb * _Color.rgb * max(0, dot(normalWS, lightDir));

                half3 reflection = texCUBE(_Cubemap, reflectDir).rgb * _ReflectColor.rgb;//获取反射颜色并乘以反射颜色

                half3 color = ambient + lerp(diffuse, reflection, _ReflectAmount) * Atten;//计算最终颜色


                return half4(color, 1);//返回最终颜色
            }

            ENDHLSL
        }
    }
}
