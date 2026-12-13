//1.透明剔除
//2.剔除模式选择
//3.阴影渲染
//4.支持Depth Priming选项
//5.支持漫反射的urp的框架
//6.支持GI的urp的框架
//7.法线贴图的支持
//8.高光反射/光泽度支持
//9.自发光支持
//10.平滑度支持
//11.多光源支持
//12. 支持pbr光照 
Shader "UnlitShader/261022PBRLitShader"//模拟unity URP官方源码的Lit的实现
{
    Properties
    {
        _BaseMap("基础贴图", 2D) = "white"{}//基础贴图
        _BaseColor("基础颜色", Color) = (1,1,1,1)//基础颜色
        _Cutoff("透明剔除阈值", Range(0,1)) = 0.5//透明剔除阈值
        [Toggle(_ALPHATEST_ON)] _AlphaTest("透明测试", Float) = 0//透明测试
        [Enum(Off,0,Front,1,Back,2)]_Cuff("剔除模式", Float) = 2.0//剔除模式

        //高度图支持
        [Toggle(_PARALLAXMAP)]_ParallaxToggle ("Parallax Toggle 视差开关", Float) = 0//高度图开关
        _ParallaxMap ("Parallax Map 视差贴图", 2D) = "Black" {}//视差贴图
        _ParallaxDepth("Parallax Depth 视差深度", Range(0.005, 0.08)) = 0.02//视差深度

        //法线贴图支持
        [Toggle(_NORMALMAP)]_NormalMapToggle("法线贴图开关", Float) = 0//法线贴图开关
        [NoScaleOffset]_BumpMap("法线贴图", 2D) = "bump"{}//法线贴图

        //自发光支持
        [Toggle(_EMISSION)]_EmissionToggle("自发光开关", Float) = 0//自发光开关
        [HDR]_EmissionColor("自发光颜色", Color) = (0, 0, 0)//自发光颜色
        [NoScaleOffset]_EmissionMap("自发光贴图", 2D) = "white"{}//自发光贴图

        //高光反射/光泽度支持
        [Toggle(_SPECULAR_SETUP)] _MetallicSpecToggle("工作流:开启则为高光(Specular),关闭则为金属度(Metallic) ", Float) = 0//高光反射光泽度开关
        //[Toggle(_SPECGLOSSMAP)]_SpecGlossMapToggle("高光反射开关", Float) = 0//高光反射开关
        //[Toggle(_SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A)]_GlossSource("指定平滑度的来源。勾选则读取基础色(Albedo)的 Alpha 通道;取消勾选则读取高光(Specular)。 ", Float) = 0//平滑度来源

        _Metallic("金属度", Range(0.0, 1.0)) = 0.5//金属度
        _Smoothness("平滑度", Range(0.0,1.0)) = 0.5//平滑度

        _SpecColor("高光反射颜色", Color) = (0.5, 0.5, 0.5, 0.5)//高光反射颜色

        [Toggle(_METALLICSPECGLOSSMAP)] _MetallicSpecGlossMapToggle("高光贴图或金属度贴图开关", Float) = 0//高光贴图或金属度贴图开关
        _MetallicSpecGlossMap("高光贴图或金属度贴图", 2D) = "white"{}//高光贴图或金属度贴图

        

        

        [Toggle(_OCCLUSIONMAP)] _OcclusionToggle("环境光遮蔽开关", Float) = 0    //遮挡贴图开关
        [NoScaleOffset] _OcclusionMap("环境光遮蔽贴图", 2D) = "white"{}                  //环境光遮蔽贴图  
        _OcclusionStrength("环境光遮蔽强度", Range(0.0, 1.0)) = 1.0                 //环境光遮蔽强度   

    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"//使用通用渲染管线
            "RenderType" = "Opaque"//不透明渲染类型
            "Queue" = "Geometry"//透明队列
        }

        HLSLINCLUDE

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            CBUFFER_START(UnityPerMaterial)
                float4 _BaseColor;          //基础颜色
                float4 _BaseMap_ST;         //基础贴图UV偏移

                half _Cutoff;               //透明剔除阈值

                float4 _EmissionColor;      //自发光颜色
                float4 _SpecColor;          //高光反射颜色
                float _Metallic;            //金属度
                float _Smoothness;          //平滑度
                float _ParallaxDepth;       //视差深度

                float _OcclusionStrength;   //环境光遮蔽强度

            CBUFFER_END

            
            

        ENDHLSL

        Pass
        {
            Name "Forwardlit"

            Tags {"LightMode" = "UniversalForward"}

            Cull [_Cuff]

            HLSLPROGRAM

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
            
            #pragma vertex SimpleLitPassVertex
            #pragma fragment SimpleLitPassFragment

            
            #pragma shader_feature _ALPHATEST_ON                    //透明测试
            #pragma shader_feature _NORMALMAP                       //法线贴图支持
            #pragma shader_feature _EMISSION                        //自发光支持
            #pragma shader_feature _METALLICSPECGLOSSMAP            //高光反射/金属度支持
            #pragma shader_feature _SMOOTHNESS_FROM_BASE_ALPHA      //平滑度来源指定
            #pragma shader_feature _OCCLUSIONMAP                    //遮挡贴图支持
            #pragma shader_feature _SPECULAR_SETUP                  //高光反射/金属度开关

            #pragma shader_feature _PARALLAXMAP                    //视差贴图支持


            #pragma multi_compile _ LIGHTMAP_ON                                       //光照贴图支持
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE   //阴影渲染支持
            #pragma multi_compile _ _AdditionalShadowOffset0ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS      //额外光照支持
            #pragma multi_compile _ _CLUSTER_LIGHT_LOOP //聚类光照支持
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOW //额外光照阴影

            #pragma multi_compile_fog
            
            
            
            struct Attributes
            {
                float3 posOS        : POSITION;
                float3 normalOS     : NORMAL;

                #if defined(_NORMALMAP) || defined(_PARALLAXMAP)
                    float4 tangentOS    : TANGENT;
                #endif

                float2 uv           : TEXCOORD0;
                float2 lightmapUV   : TEXCOORD1;//光照贴图坐标系
                float4 color        : COLOR;
            };
            
            struct Varyings
            {
                float4 posCS        : SV_POSITION;
                float2 uv           : TEXCOORD0;
                DECLARE_LIGHTMAP_OR_SH(lightmapUV, vertexSH, 1);//光照贴图坐标系

                float3 posWS        : TEXCOORD2;//世界空间位置

                //法线贴图支持
                #if defined(_NORMALMAP) || defined(_PARALLAXMAP)
                    half4 normalWS      : TEXCOORD3;//世界空间切线
                    half4 tangentWS     : TEXCOORD4;//世界空间切线
                    half4 bitangentWS   : TEXCOORD5;//世界空间切线
                #else
                    float3 normalWS     : TEXCOORD3;//世界空间法线
                #endif

                //额外光照支持
                #ifdef _ADDITIONAL_LIGHTS_VERTEX

                    half4 fogFactorAndVertexLight : TEXCOORD6;// x :  雾效信息，yzw :  顶点光照信息

                #else
                    half fogFactor : TEXCOORD6;//雾因子
                #endif

                //阴影渲染支持
                #ifdef REQUIRES_VERTEX_SHADOW_COORD_INTERPOLATOR
                    float4 shadowCoord : TEXCOORD7;//阴影坐标
                #endif

                
                float4 color        : COLOR;
            };
            
            //顶点着色器
            Varyings SimpleLitPassVertex (Attributes IN)
            {
                Varyings OUT = (Varyings)0;
                //接收一个物体空间的顶点位置，返回一个 VertexPositionInputs 结构体。包含了各种空间下的位置信息
                //float3 positionWS;   // 世界空间位置
                //float4 positionVS;   // 视图空间位置（观察空间）
                //float4 positionCS;   // 裁剪空间位置（齐次坐标）
                //float4 positionNDC;  // NDC 空间位置（归一化设备坐标）
                //float3 positionRWS;  // 相对世界空间位置（用于消除大坐标精度问题）
                VertexPositionInputs positionInputs = GetVertexPositionInputs(IN.posOS.xyz);
                OUT.posCS = positionInputs.positionCS;
                OUT.posWS = positionInputs.positionWS;

                //接收一个物体空间的顶点法线，返回一个 VertexNormalInputs 结构体。包含了各种空间下的法线信息
                //float3 normalWS;   // 世界空间法线
                //float3 normalVS;   // 视图空间法线（观察空间）
                //float3 normalNDC;  // NDC 空间法线（归一化设备坐标）
                //float3 normalRWS;  // 相对世界空间法线（用于消除大坐标精度问题）
                #if defined(_NORMALMAP) || defined(_PARALLAXMAP)     //如果开启了法线贴图支持或视差贴图支持
                    VertexNormalInputs normalInputs = GetVertexNormalInputs(IN.normalOS, IN.tangentOS);//如果开启了法线贴图支持，就传入法线和切线
                #else               //没开启法线贴图支持和视差贴图支持
                    VertexNormalInputs normalInputs = GetVertexNormalInputs(IN.normalOS);//没开启法线贴图支持，只传入法线，不传入切线
                #endif


                half3 viewDirWS = GetWorldSpaceViewDir(positionInputs.positionWS);//世界空间视图方向
                

                #if defined(_NORMALMAP) || defined(_PARALLAXMAP)
                    OUT.normalWS = half4(normalInputs.normalWS, viewDirWS.x);//世界空间法线
                    OUT.tangentWS = half4(normalInputs.tangentWS, viewDirWS.y);//世界空间切线
                    OUT.bitangentWS = half4(normalInputs.bitangentWS, viewDirWS.z);//世界空间切线
                #else
                    OUT.normalWS = NormalizeNormalPerVertex(normalInputs.normalWS);//世界空间法线
                #endif


                half fogFactor = ComputeFogFactor(positionInputs.positionCS.z);//计算雾因子
                half3 vertexLight = VertexLighting(positionInputs.positionWS, normalInputs.normalWS);//顶点光照信息


                //额外光照支持
                #ifdef _ADDITIONAL_LIGHTS_VERTEX
                    OUT.fogFactorAndVertexLight = half4(fogFactor, vertexLight);//雾因子x:  顶点光照信息，yzw
                #else
                    OUT.fogFactor = fogFactor;//雾因子
                #endif


                #ifdef REQUIRES_VERTEX_SHADOW_COORD_INTERPOLATOR        //如果开启顶点阴影坐标插值，就使用顶点阴影坐标
                    OUT.shadowCoord = GetShadowCoord(positionInputs);//阴影坐标
                #endif

                //OUT.normalWS = normalInputs.normalWS;//世界空间法线

                //
                OUTPUT_LIGHTMAP_UV(IN.lightmapUV, unity_LightmapST, OUT.lightmapUV);//光照贴图坐标系
                OUTPUT_SH(OUT.normalWS, OUT.vertexSH);//阴影坐标系

                OUT.uv = TRANSFORM_TEX(IN.uv, _BaseMap);
                OUT.color = IN.color;

                return OUT;
            }


           #include "PBRSurface.hlsl"       //包含PBRSurface.hlsl文件
           #include "PBRinput.hlsl"         //包含PBRinput.hlsl文件
           

            //计算光照
            half4 SimpleLitPassFragment (Varyings IN) : SV_Target
            {
                SurfaceData surfaceData;//表面数据
                InitSurfaceData(IN, surfaceData);//初始化表面数据

                InputData inputData;//输入数据
                InitInputData(IN, surfaceData.normalTS, inputData);//初始化输入数据
                
                half4 color = UniversalFragmentPBR(inputData, surfaceData);//计算光照

                color.rgb = MixFog(color.rgb, inputData.fogCoord);//混合雾因子

                return color;//返回颜色

            }
            ENDHLSL
        }

        Pass
        {
            Name "ShadowCaster"

            Tags {"LightMode" = "ShadowCaster"}

            zWrite On//开启深度写入
            zTest LEqual//开启深度测试

            ColorMask 0//关闭颜色写入
            Cull [_Cuff]

            HLSLPROGRAM

            //材质相关
            #pragma shader_feature _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A//开启平滑度贴图通道A

            #pragma multi_compile_instancing//开启实例化
 
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW//支持局部光

            #pragma vertex ShadowPassVertex
            #pragma fragment ShadowPassFragment

            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/CommonMaterial.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/SurfaceInput.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/ShadowCasterPass.hlsl"

            ENDHLSL


        }

        Pass
        {
            Name "DepthOnly"
            Tags {"LightMode" = "DepthNormalsOnly"}

            ZWrite On//开启深度写入
            ZTest LEqual//开启深度测试

            ColorMask 0//关闭颜色写入
            Cull [_Cuff]

            HLSLPROGRAM

            #pragma shader_feature _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A//开启平滑度贴图通道A

            #pragma multi_compile_instancing//开启实例化

            //阴影相关
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW//支持局部光

            #pragma vertex DepthOnlyVertex
            #pragma fragment DepthOnlyFragment

            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/CommonMaterial.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/SurfaceInput.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/DepthOnlyPass.hlsl"


            ENDHLSL
        }
    }


}