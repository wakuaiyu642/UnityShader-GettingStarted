// ============================================================================
//  PBR Learning · 最简 PBR（游戏可用版）
//
//  这个文件只做一件事：把一个「真实的球体网格」用物理正确的方式照亮。
//  和 Shadertoy 版最大的区别：
//    Shadertoy 自己算几何（SDF 光线步进）+ 自己算灯光 + 自己算 IBL；
//    游戏里几何来自 Mesh，灯光/环境光来自 Unity，我们只写「表面着色器」。
//
//  PBR 的核心公式（Cook-Torrance）：
//    Lo = ∫ (kd * albedo/π + D*G*F / (4*NdotL*NdotV)) * Li * NdotL dω
//    其中：
//      D = GGX 法线分布      —— 微表面朝向半程向量 H 的比例
//      G = Smith 几何遮蔽    —— 微表面互相遮挡的比例
//      F = Schlick 菲涅尔    —— 随视角变化的反射率
//    IBL（环境光）用 Split-Sum 近似：
//      漫反射 = SH 环境辐照度 * albedo
//      高光   = 预滤波环境贴图 * (F0*A + B)
//
//  想看更完整的对照实现：Assets/UnityShader/Shadertoy（同一套数学的 Shadertoy 版）
// ============================================================================

Shader "Custom/PBR Simple (Learning)"
{
    Properties
    {
        [MainTexture] _BaseMap ("反照率贴图 (Albedo)", 2D) = "white" {}
        [MainColor]   _BaseColor ("反照率颜色", Color) = (1, 1, 1, 1)

        _Metallic   ("金属度 (0=塑料/1=金属)", Range(0.0, 1.0)) = 0.0
        _Smoothness ("光滑度 (0=粗糙/1=镜面)", Range(0.0, 1.0)) = 0.5

        [Toggle(_NORMALMAP)] _UseNormalMap ("使用法线贴图", Float) = 0
        [Normal][NoScaleOffset] _NormalMap ("法线贴图", 2D) = "bump" {}
        _NormalScale ("法线强度", Range(0.0, 2.0)) = 1.0

        _AmbientStrength       ("环境光强度 (漫反射 IBL)", Range(0.0, 2.0)) = 1.0
        _EnvReflectionStrength ("环境反射强度 (高光 IBL)", Range(0.0, 2.0)) = 1.0
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
            "RenderType"     = "Opaque"
            "Queue"          = "Geometry"
        }

        // ====================================================================
        //  Pass 1：主渲染（把 PBR 结果写进相机颜色）
        // ====================================================================
        Pass
        {
            Name "ForwardLit"
            Tags { "LightMode" = "UniversalForward" }

            HLSLPROGRAM
            #pragma target 3.0
            #pragma vertex   Vert
            #pragma fragment Frag

            // 法线贴图开关（材质 Inspector 里的勾选框）
            #pragma shader_feature_local _NORMALMAP

            // 主光阴影（URP 根据相机/灯光自动切换关键字）
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            // 材质参数（CBUFFER 让 SRP Batcher 正常工作）
            CBUFFER_START(UnityPerMaterial)
                float4 _BaseMap_ST;
                half4  _BaseColor;
                half   _Metallic;
                half   _Smoothness;
                half   _NormalScale;
                half   _UseNormalMap;
                half   _AmbientStrength;
                half   _EnvReflectionStrength;
            CBUFFER_END

            TEXTURE2D(_BaseMap);
            SAMPLER(sampler_BaseMap);

            TEXTURE2D(_NormalMap);
            SAMPLER(sampler_NormalMap);

            #define PBR_PI 3.14159265359
            #define MIN_ROUGHNESS 0.045   // 避免 roughness=0 时高光无限亮/走样

            // ================================================================
            //  1. BRDF 的三个核心函数
            // ================================================================

            // ---- D：GGX / Trowbridge-Reitz 法线分布函数 ----
            // 表示「有多少比例的微表面法线 = 半程向量 H」
            // D = α² / (π * ((N·H)²(α²-1) + 1)²)   （α = roughness²）
            half D_GGX(half NdotH, half perceptualRoughness)
            {
                half a  = perceptualRoughness * perceptualRoughness;  // α
                half a2 = a * a;
                half d  = NdotH * NdotH * (a2 - 1.0) + 1.0;
                return a2 / max(PBR_PI * d * d, 1e-7);
            }

            // ---- G：Smith 几何遮蔽（与分母合并成可见性项 V）----
            // 表示「同时被看见、又被打亮的微表面比例」
            // 这里用 Filament 的 height-correlated Smith：
            // V = 0.5 / (NdotL*√(NdotV²(1-α²)+α²) + NdotV*√(NdotL²(1-α²)+α²))
            // 注意：这个 V 已经包含了 1/(4*NdotL*NdotV)，所以最终 specular = D*V*F
            half V_SmithGGXCorrelated(half NdotV, half NdotL, half perceptualRoughness)
            {
                half a  = perceptualRoughness * perceptualRoughness;
                half a2 = a * a;

                half lambdaV = NdotL * sqrt(NdotV * NdotV * (1.0 - a2) + a2);
                half lambdaL = NdotV * sqrt(NdotL * NdotL * (1.0 - a2) + a2);

                return 0.5 / max(lambdaV + lambdaL, 1e-7);
            }

            // ---- F：Schlick 菲涅尔近似 ----
            // 表示「不同角度下反射多少比例的光」：
            //   F = F0 + (1 - F0) * (1 - cosθ)^5
            // 电介质的 F0 ≈ 0.04（4%），金属的 F0 = 反照率颜色
            half3 F_Schlick(half cosTheta, half3 F0)
            {
                return F0 + (1.0 - F0) * pow(1.0 - cosTheta, 5.0);
            }

            // ================================================================
            //  2. 直接光：一盏主灯（带阴影）的 Cook-Torrance BRDF
            // ================================================================
            half3 EvaluateDirectBRDF(half3 N, half3 V, half3 L,
                                     half3 albedo, half metallic,
                                     half perceptualRoughness, half3 F0)
            {
                half NdotL = saturate(dot(N, L));
                if (NdotL <= 0.0)
                    return half3(0.0, 0.0, 0.0);

                half NdotV = saturate(dot(N, V)) + 1e-5;

                half3 H = normalize(L + V);
                half NdotH = saturate(dot(N, H));
                half LdotH = saturate(dot(L, H));

                half  D = D_GGX(NdotH, perceptualRoughness);
                half  Vis = V_SmithGGXCorrelated(NdotV, NdotL, perceptualRoughness);
                half3 F = F_Schlick(LdotH, F0);

                half3 specular = D * Vis * F;

                // 能量守恒：金属没有漫反射，电介质才有
                half3 kD = (1.0 - F) * (1.0 - metallic);
                half3 diffuse = kD * albedo / PBR_PI;

                return (diffuse + specular) * NdotL;
            }

            // ================================================================
            //  3. 环境 BRDF 近似（Split-Sum 的第二项）
            // ================================================================
            // 预积分 ∫(F0*A + B) 的解析近似（Karis / UE4 mobile 常用）
            half2 EnvBRDFApprox(half NdotV, half perceptualRoughness)
            {
                const half4 c0 = half4(-1.0, -0.0275, -0.572, 0.022);
                const half4 c1 = half4( 1.0,  0.0425,  1.040, -0.040);

                half4 r = perceptualRoughness * c0 + c1;
                half  a004 = min(r.x * r.x, exp2(-9.28 * NdotV)) * r.x + r.y;
                return half2(-1.04, 1.04) * a004 + r.zw;
            }

            // ================================================================
            //  4. 间接光：IBL（漫反射 = SH，高光 = 预滤波环境图）
            // ================================================================
            half3 EvaluateIBL(half3 N, half3 V, float3 positionWS,
                              half3 albedo, half metallic,
                              half perceptualRoughness, half3 F0)
            {
                half NdotV = saturate(dot(N, V)) + 1e-5;

                // ---- 漫反射 IBL ----
                // SampleSH 是 Unity 提供的环境球谐辐照度（来源：天空盒 / Light Probes）
                half3 irradiance = SampleSH(N) * _AmbientStrength;
                half3 diffuseIBL = irradiance * albedo * (1.0 - metallic);

                // ---- 高光 IBL ----
                half3 R = reflect(-V, N);
                // GlossyEnvironmentReflection 会采样「反射探针/天空盒」的预滤波 cubemap，
                // mip 级别由 perceptualRoughness 决定（越粗糙越模糊）
                half3 prefiltered = GlossyEnvironmentReflection(R, positionWS, perceptualRoughness, 1.0)
                                  * _EnvReflectionStrength;

                half2 AB = EnvBRDFApprox(NdotV, perceptualRoughness);
                half3 specularIBL = prefiltered * (F0 * AB.x + AB.y);

                return diffuseIBL + specularIBL;
            }

            // ================================================================
            //  5. 顶点 / 片元
            // ================================================================
            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS   : NORMAL;
                float4 tangentOS  : TANGENT;
                float2 uv         : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                float3 normalWS   : TEXCOORD1;
                float4 tangentWS  : TEXCOORD2;   // xyz = 切线, w = 副切线符号
                float2 uv         : TEXCOORD3;
            };

            Varyings Vert(Attributes input)
            {
                Varyings output = (Varyings)0;

                VertexPositionInputs positionInputs = GetVertexPositionInputs(input.positionOS.xyz);

                output.positionCS = positionInputs.positionCS;
                output.positionWS = positionInputs.positionWS;

                output.normalWS = TransformObjectToWorldNormal(input.normalOS);

                // 切线需要乘 tangent 的符号（处理镜像/负缩放）
                output.tangentWS = float4(
                    TransformObjectToWorldDir(input.tangentOS.xyz),
                    input.tangentOS.w * GetOddNegativeScale());

                output.uv = TRANSFORM_TEX(input.uv, _BaseMap);

                return output;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                // ---------- 1) 采样材质 ----------
                half4 baseMap = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, input.uv);
                half3 albedo = baseMap.rgb * _BaseColor.rgb;

                half metallic = saturate(_Metallic);
                half smoothness = saturate(_Smoothness);
                // 感知粗糙度 = 1 - 光滑度（URP 的 Smoothness 就是感知光滑度）
                half perceptualRoughness = max(1.0 - smoothness, MIN_ROUGHNESS);

                // ---------- 2) 法线 ----------
                half3 N = normalize(input.normalWS);

                #ifdef _NORMALMAP
                    half3 normalTS = UnpackNormalScale(
                        SAMPLE_TEXTURE2D(_NormalMap, sampler_NormalMap, input.uv), _NormalScale);

                    half3 tangentWS   = normalize(input.tangentWS.xyz);
                    half3 bitangentWS = cross(N, tangentWS) * input.tangentWS.w;
                    half3x3 tangentToWorld = half3x3(tangentWS, bitangentWS, N);

                    N = normalize(mul(normalTS, tangentToWorld));
                #endif

                // ---------- 3) 基础参数 ----------
                half3 V  = normalize(GetWorldSpaceViewDir(input.positionWS));  // 表面 -> 相机
                half3 F0 = lerp(half3(0.04, 0.04, 0.04), albedo, metallic);    // 电介质 4%，金属用 albedo

                // ---------- 4) 直接光：主光（含阴影） ----------
                float4 shadowCoord = TransformWorldToShadowCoord(input.positionWS);
                Light mainLight = GetMainLight(shadowCoord);

                half atten = mainLight.distanceAttenuation * mainLight.shadowAttenuation;
                half3 direct = EvaluateDirectBRDF(N, V, mainLight.direction,
                                                 albedo, metallic, perceptualRoughness, F0)
                             * mainLight.color * atten;

                // ---------- 5) 间接光：IBL ----------
                half3 indirect = EvaluateIBL(N, V, input.positionWS,
                                             albedo, metallic, perceptualRoughness, F0);

                // ---------- 6) 输出（线性 HDR 颜色，交给相机后处理/tonemapping） ----------
                half3 color = direct + indirect;
                return half4(color, baseMap.a * _BaseColor.a);
            }
            ENDHLSL
        }

        // ====================================================================
        //  Pass 2：阴影投射（让球体能在地面/其它物体上投下阴影）
        //  直接复用 URP 自带的标准 Pass，避免自己写偏置/级联逻辑出错
        // ====================================================================
        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode" = "ShadowCaster" }

            ZWrite On
            ZTest LEqual
            ColorMask 0
            Cull Back

            HLSLPROGRAM
            #pragma target 3.0
            #pragma vertex   ShadowPassVertex
            #pragma fragment ShadowPassFragment
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW

            #include "Packages/com.unity.render-pipelines.universal/Shaders/ShadowCasterPass.hlsl"
            ENDHLSL
        }

        // ====================================================================
        //  Pass 3：深度（深度预通道 / 深度纹理需要）
        // ====================================================================
        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode" = "DepthOnly" }

            ZWrite On
            ColorMask 0
            Cull Back

            HLSLPROGRAM
            #pragma target 3.0
            #pragma vertex   DepthOnlyVertex
            #pragma fragment DepthOnlyFragment

            #include "Packages/com.unity.render-pipelines.universal/Shaders/DepthOnlyPass.hlsl"
            ENDHLSL
        }
    }
}
