Shader "Chapter10/Refraction"
{
    Properties
    {
        _BaseColor ("Base Color", Color) = (1, 1, 1, 1)
        _RefractionColor ("Refraction Color", Color) = (1, 1, 1, 1)
        _RefractionAmount ("Refraction Amount", Range(0, 1)) = 1
        _RefractionRatio ("Refraction Ratio", Range(0.1, 1)) = 0.5
        _Cubemap ("Cubemap", Cube) = "_Skybox" {}
    }

    SubShader
    {
        Tags 
        {
            "RenderPipeline" = "UniversalPipeline"
            "RenderType" = "Opaque"
            "Queue" = "Geometry"
        }

        HLSLINCLUDE

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            CBUFFER_START(UnityPerMaterial)
                half4 _BaseColor;
                half4 _RefractionColor;
                half _RefractionAmount;
                half _RefractionRatio;
            CBUFFER_END

            samplerCUBE _Cubemap;

        ENDHLSL

        Pass
        {
            Name "Refraction"
            
            HLSLPROGRAM

            #pragma vertex vert
            #pragma fragment frag

            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                half3 ViewDirWS : TEXCOORD1;
                half3 normalWS : TEXCOORD2;
                half3 RefractDir : TEXCOORD3;
            };

            Varyings vert(Attributes input)
            {
                Varyings output = (Varyings)0;

                VertexPositionInputs positionInputs = GetVertexPositionInputs(input.positionOS.xyz);
                output.positionWS = positionInputs.positionWS.xyz;
                output.positionCS = positionInputs.positionCS;

                VertexNormalInputs normalInputs = GetVertexNormalInputs(input.normalOS);
                output.normalWS = normalInputs.normalWS;
                
                output.ViewDirWS = normalize(GetWorldSpaceViewDir(output.positionWS));

                output.RefractDir = refract(-output.ViewDirWS, normalize(output.normalWS), _RefractionRatio);//获得

                return output;
            }

            half4 frag(Varyings input) : SV_Target
            {
                half3 normalWS = normalize(input.normalWS);

                half3 RefractDir = normalize(input.RefractDir);

                Light mainLight = GetMainLight();
                half3 LightDir = normalize(mainLight.direction);

                half Atten = mainLight.distanceAttenuation * mainLight.shadowAttenuation;  //计算光照衰减

                half3 ambient = SampleSH(normalWS) * _BaseColor.rgb * 0.03;

                half3 diffuse = mainLight.color * _BaseColor.rgb * max(0, dot(normalWS, LightDir));

                half3 refraction = texCUBE(_Cubemap, input.RefractDir).rgb * _RefractionColor.rgb;

                half3 Color = ambient + lerp(diffuse, refraction, _RefractionAmount) * Atten;

                return half4(Color, 1);
            };

            ENDHLSL


        }
    }
}