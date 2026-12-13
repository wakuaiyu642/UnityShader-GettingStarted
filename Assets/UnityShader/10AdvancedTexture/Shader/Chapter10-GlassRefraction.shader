Shader "Chapter10/GlassRefraction"
{
    Properties
    {
        _MainTex ("Main Tex 颜色贴图", 2D) = "white" {}
        _BumpMap ("Bump Map 法线贴图", 2D) = "bump" {}
        _CubeMap ("Environment Cubemap 环境贴图", Cube) = "_Skybox" {}
        _Distortion ("Distortion 扭曲", Range(0, 100)) = 10
        _RefractAmount ("Refract Amount 反射量", Range(0.0, 1.0)) = 1.0
    }

    SubShader
    {
        Tags 
        { 
            "RenderType" = "Opaque"                 //不透明渲染类型
            "RenderPipeline" = "UniversalPipeline"  //使用通用渲染管线
            "Queue" = "Transparent"                 //透明队列
        }

        HLSLINCLUDE

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            CBUFFER_START(UnityPerMaterial)
                float4 _MainTex_ST;
                float4 _BumpMap_ST;
                float _Distortion;//扭曲量
                half _RefractAmount;//反射量
            CBUFFER_END

        ENDHLSL



        Pass
        {
            HLSLPROGRAM

            #pragma vertex vert
            #pragma fragment frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareOpaqueTexture.hlsl"

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);

            TEXTURE2D(_BumpMap);
            SAMPLER(sampler_BumpMap);

            TEXTURECUBE(_CubeMap);
            SAMPLER(sampler_CubeMap);



            struct Attributes//顶点属性
            {
                float4 positionOS : POSITION;
                float3 normalOS : NORMAL;
                float4 tangentOS : TANGENT;
                float2 uv : TEXCOORD0;
                

            };

            struct Varyings//片元属性
            {
                float4 positionCS : SV_POSITION;
                float4 TtoW0 : TEXCOORD0;
                float4 TtoW1 : TEXCOORD1;
                float4 TtoW2 : TEXCOORD2;
                float4 scrPos : TEXCOORD3;
                float4 uv : TEXCOORD4;
            };

            

            Varyings vert(Attributes IN)
            {
                Varyings OUT;

                OUT.uv.xy = TRANSFORM_TEX(IN.uv, _MainTex);//目的是省寄存器
                OUT.uv.zw = TRANSFORM_TEX(IN.uv, _BumpMap);//把uv坐标乘以平铺和偏移，再合并一起传给片元着色器

                VertexPositionInputs positionInputs = GetVertexPositionInputs(IN.positionOS.xyz);
                OUT.positionCS = positionInputs.positionCS;
                half3 positionWS = positionInputs.positionWS;

                OUT.scrPos = ComputeScreenPos(OUT.positionCS);

                VertexNormalInputs normalInputs = GetVertexNormalInputs(IN.normalOS, IN.tangentOS);
                half3 normalWS = normalInputs.normalWS;
                half3 tangentWS = normalInputs.tangentWS;
                half3 bitangentWS = normalInputs.bitangentWS;

                OUT.TtoW0 = half4(tangentWS.x, bitangentWS.x, normalWS.x, positionWS.x);
                OUT.TtoW1 = half4(tangentWS.y, bitangentWS.y, normalWS.y, positionWS.y);
                OUT.TtoW2 = half4(tangentWS.z, bitangentWS.z, normalWS.z, positionWS.z);



                return OUT;
            }

            half4 frag(Varyings IN) : SV_Target
            {
                float3 positionWS = float3(IN.TtoW0.w, IN.TtoW1.w, IN.TtoW2.w);
                float3 ViewDir = normalize(GetWorldSpaceViewDir(positionWS));

                half4 texColor = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, IN.uv.xy);//采样颜色贴图
                

                half3 bump = UnpackNormal(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, IN.uv.zw));//采样法线贴图，返回法线向量
                half2 offset = bump.xy * _Distortion * _CameraOpaqueTexture_TexelSize.xy;//获得折射纹理的偏素大小
                IN.scrPos.xy = offset * IN.scrPos.z + IN.scrPos.xy;//计算折射纹理的屏幕坐标
                half3 refrCol = SAMPLE_TEXTURE2D(_CameraOpaqueTexture, sampler_CameraOpaqueTexture, IN.scrPos.xy/IN.scrPos.w).rgb;//采样折射颜色 
                


                bump = normalize(half3(dot(IN.TtoW0.xyz, bump), dot(IN.TtoW1.xyz, bump), dot(IN.TtoW2.xyz, bump)));
                //反射方向和颜色
                half3 reflDir = reflect(-ViewDir, bump);
                half3 reflCol = SAMPLE_TEXTURECUBE(_CubeMap, sampler_CubeMap, reflDir).rgb * texColor.rgb;

                half3 finalColor = reflCol * (1 - _RefractAmount) + refrCol * _RefractAmount;//反射颜色和折射颜色的混合
                return half4(finalColor, 1.0);
            }
            ENDHLSL
        }
    }
}
