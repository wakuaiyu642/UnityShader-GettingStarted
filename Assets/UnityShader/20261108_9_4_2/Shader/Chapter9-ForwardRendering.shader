Shader "Unity Shader Book/Chapter9/ForwardRendering"
{
    Properties
    {
        _Diffuse ("Diffuse", Color) = (1, 1, 1, 1)
        _Specular ("Specular", Color) = (1, 1, 1, 1)
        _Gloss ("Gloss", Range(8.0, 256.0)) = 20
    }

    SubShader
    {
        Tags { "RenderPipeline" = "UniversalPipeline" "Queue" = "Geometry" "RenderType" = "Opaque" }

        Pass
        {
            Tags {"LightMode" = "UniversalForward"}

            HLSLPROGRAM

            #pragma vertex vert
            #pragma fragment frag

            //额外光源（点光/聚光/额外方向光）
            #pragma multi_compile _ _ADDITIONAL_LIGHTS
            #pragma multi_compile _ _ADDITIONAL_LIGHT_SHADOWS
            //URP 渲染路径关键字：Forward+（Cluster Light Loop）时必须声明，
            //否则 GetAdditionalLightsCount() 恒为 0，点光源不会生效
            #pragma multi_compile _ _CLUSTER_LIGHT_LOOP

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            struct a2v
            {
                float4 vertex : POSITION;
                float3 normal : NORMAL;
            };

            struct v2f
            {
                float4 pos : SV_POSITION;
                float3 worldNormal : TEXCOORD0;
                float3 worldPos : TEXCOORD1;
            };

            CBUFFER_START(UnityPerMaterial)
                half4 _Diffuse;
                half4 _Specular;
                float _Gloss;
            CBUFFER_END

            v2f vert(a2v v)
            {
                v2f o;
                o.pos = TransformObjectToHClip(v.vertex.xyz);//裁剪空间位置
                o.worldNormal = TransformObjectToWorldNormal(v.normal);//世界空间法线
                o.worldPos = TransformObjectToWorld(v.vertex.xyz);//世界空间位置
                return o;
            }

            //计算单盏额外光源的 Blinn-Phong 颜色（额外方向光、点光源、聚光灯通用）
            half3 CalcAdditionalLight(Light light, half3 worldNormal, half3 viewDir)
            {
                half3 lightDir = normalize(light.direction);

                //漫反射
                half3 diffuse = light.color * _Diffuse.rgb * max(0, dot(worldNormal, lightDir));

                //高光
                half3 halfDir = normalize(lightDir + viewDir);
                half3 specular = light.color * _Specular.rgb * pow(max(0, dot(worldNormal, halfDir)), _Gloss);

                //衰减：点光/聚光有效，方向光为 1
                half atten = light.distanceAttenuation * light.shadowAttenuation;

                return (diffuse + specular) * atten;
            }

            half4 frag(v2f i) : SV_Target
            {
                half3 worldNormal = normalize(i.worldNormal);
                half3 viewDir = normalize(GetCameraPositionWS() - i.worldPos);

                //环境光
                half3 ambient = SampleSH(worldNormal);

                //初始化颜色累加器
                half3 finalColor = ambient;

                //主光源（第一盏像素光）
                Light mainLight = GetMainLight();
                half3 mainLightDir = normalize(mainLight.direction);

                //主光源漫反射
                half3 mainDiffuse = mainLight.color * _Diffuse.rgb * max(0, dot(worldNormal, mainLightDir));

                //主光源高光
                half3 mainHalfDir = normalize(mainLightDir + viewDir);
                half3 mainSpecular = mainLight.color * _Specular.rgb * pow(max(0, dot(worldNormal, mainHalfDir)), _Gloss);

                //主光源衰减
                half mainAtten = mainLight.distanceAttenuation * mainLight.shadowAttenuation;
                finalColor += (mainDiffuse + mainSpecular) * mainAtten;

                //添加其他光源（点光源等），等价于书本的 ForwardAdd Pass
                #ifdef _ADDITIONAL_LIGHTS
                    #if USE_CLUSTER_LIGHT_LOOP
                        //Forward+：额外的方向光放在光源数组最前面，Cluster 循环只覆盖局部（点/聚）光源，
                        //所以要先单独处理这部分额外方向光
                        [loop] for (uint dirLightIndex = 0; dirLightIndex < min(URP_FP_DIRECTIONAL_LIGHTS_COUNT, MAX_VISIBLE_LIGHTS); dirLightIndex++)
                        {
                            CLUSTER_LIGHT_LOOP_SUBTRACTIVE_LIGHT_CHECK
                            finalColor += CalcAdditionalLight(GetAdditionalLight(dirLightIndex, i.worldPos), worldNormal, viewDir);
                        }
                    #endif

                    //LIGHT_LOOP_BEGIN/END 会根据渲染路径自动展开：
                    //  Forward ：普通 for 循环（逐对象光源列表，受 URP Asset 的每物体光源上限约束）
                    //  Forward+：遍历当前像素所在 Cluster 中的光源
                    #if USE_CLUSTER_LIGHT_LOOP
                        InputData inputData = (InputData)0;
                        inputData.positionWS = i.worldPos;
                        inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(i.pos);
                    #endif

                    LIGHT_LOOP_BEGIN(GetAdditionalLightsCount())
                        finalColor += CalcAdditionalLight(GetAdditionalLight(lightIndex, i.worldPos), worldNormal, viewDir);
                    LIGHT_LOOP_END
                #endif

                return half4(finalColor, 1);
            }
            ENDHLSL
        }
    }
}
