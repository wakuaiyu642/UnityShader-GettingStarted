Shader "Chapter10/Fresnel"
{
    Properties
    {
        _Color ("Color", Color) = (1, 1, 1, 1)
        _FresnelScale ("Fresnel Scale", Range(0, 1)) = 0.5
        _Cubemap ("Cubemap", Cube) = "_Skybox" {} 
    }

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        HLSLINCLUDE

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            CBUFFER_START(UnityPerMaterial)
                half4 _Color;
                half _FresnelScale;
            CBUFFER_END

        ENDHLSL

        Pass
        {
            HLSLPROGRAM

            #pragma vertex vert
            #pragma fragment frag
            
            samplerCUBE _Cubemap;

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                half3 positionWS : TEXCOORD0;
                half3 normalWS : TEXCOORD1;
                half3 ViewDir : TEXCOORD2;
                half3 ReflectDir : TEXCOORD3;
            };

            CBUFFER_START(UnityPerMaterial)
                
            CBUFFER_END

            Varyings vert(Attributes IN)
            {
                Varyings OUT;
                VertexPositionInputs positionInputs = GetVertexPositionInputs(IN.positionOS);
                OUT.positionCS = positionInputs.positionCS;
                OUT.positionWS = positionInputs.positionWS;

                VertexNormalInputs normalInputs = GetVertexNormalInputs(IN.normalOS);
                OUT.normalWS = normalInputs.normalWS;

                OUT.ViewDir = normalize(GetWorldSpaceViewDir(positionInputs.positionWS));
                OUT.ReflectDir = reflect(-OUT.ViewDir, OUT.normalWS);


                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                half3 positionWS = normalize(IN.positionWS);
                half3 ReflectDir = normalize(IN.ReflectDir);
                half3 ViewDir = normalize(IN.ViewDir);
                half3 normalWS = normalize(IN.normalWS);

                Light mainLight = GetMainLight();
                half3 lightColor = mainLight.color.rgb;
                half3 lightDir = normalize(mainLight.direction);

                //衰减
                half Atten = mainLight.distanceAttenuation * mainLight.shadowAttenuation;

                //环境光
                half3 ambient = SampleSH(positionWS) * _Color.rgb * 0.03;
                //漫反射
                half3 diffuse = lightColor.rgb * _Color.rgb * max(0, dot(IN.normalWS, lightDir));

                //反射映射
                half3 reflection = texCUBE(_Cubemap, ReflectDir);

                //菲涅耳
                half fresnel = _FresnelScale + (1 - _FresnelScale) * pow(1 - dot(ViewDir, normalWS), 5);



                half3 color = ambient + lerp(diffuse, reflection, saturate(fresnel)) * Atten;
                return half4(color, 1);
            }
            ENDHLSL
        }
    }
}
