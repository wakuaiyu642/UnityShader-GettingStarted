// ============================================================================
//  Shadertoy PBR + IBL 移植 · Image Pass：最终 PBR 渲染
//  对应 Shadertoy 的 "Image" 标签页
//
//  场景内容（全部由 SDF 光线步进实时生成，没有真实网格）：
//    - 9 个球体（3x3 的重复域，不同金属度 / 粗糙度 / 反照率）
//    - 2 个点光源
//    - 直接光 + 漫反射 IBL（Buffer B 的球谐）+ 高光 IBL（Buffer C 的预滤波图 + BRDF LUT）
//
//  输入：
//    _BufferA      : 相机状态（位置）
//    _BufferB      : SH 矩阵 + equirect 环境图
//    _BufferC      : 预滤波环境图 atlas + BRDF 积分图
//    _DetailTexture: 细节纹理（三平面映射，用于法线扰动 / 金属度 / 粗糙度变化）
//
//  原版顶部的开关（#define）都保留了，方便对照学习：
//    LIGHTS      : 两个点光源
//    ANIMATE_LIGHTS : 让光源动起来
//    TONEMAPPING : ACES 色调映射
//    DISPLAY_*   : 调试用，显示各个中间结果
// ============================================================================

Shader "Hidden/Shadertoy/Image_PBR"
{
    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
            "RenderType" = "Opaque"
        }

        Pass
        {
            Name "ShadertoyImagePBR"

            ZTest Always
            ZWrite Off
            Cull Off

            HLSLPROGRAM
            #pragma vertex ShadertoyFullscreenVert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "ShadertoyCommon.hlsl"

            // ------------------------------------------------------------------
            //  输入贴图
            // ------------------------------------------------------------------
            TEXTURE2D(_BufferA);        // 相机状态
            TEXTURE2D(_BufferB);        // SH 矩阵 + equirect 环境图
            TEXTURE2D(_BufferC);        // 预滤波环境图 atlas + BRDF LUT
            TEXTURE2D(_DetailTexture);  // 细节纹理（iChannel3）

            // ------------------------------------------------------------------
            //  调试开关（默认关闭）
            // ------------------------------------------------------------------
            //#define DISPLAY_DIFFUSE_SH       // 显示 SH 漫反射结果
            //#define DISPLAY_ENVIRONMENT_MAP  // 显示 Buffer B 的环境图
            //#define DISPLAY_SPECULAR_MAPS    // 显示 Buffer C 的预滤波图

            // 两个点光源
            #define LIGHTS
            // 让光源绕场景旋转
            //#define ANIMATE_LIGHTS
            // ACES 色调映射
            #define TONEMAPPING

            // ------------------------------------------------------------------
            //  可调常量（与原版一致）
            // ------------------------------------------------------------------
            static const float3 lightColour = float3(1.0, 1.0, 1.0);

            // 三平面细节纹理的平铺尺度与混合锐度
            static const float3 DETAIL_SCALE       = float3(0.05, 0.05, 0.05);
            static const float3 BLENDING_SHARPNESS = float3(2.0, 2.0, 2.0);
            static const float  DETAIL_HEIGHT      = 0.05;

            // 环境光强度 / 曝光
            static const float AMBIENT_STRENGTH = 1.0;
            static const float EXPOSURE         = 1.0;

            // 软阴影锐度
            static const float SHADOW_SHARPNESS = 8.0;

            // SDF 光线步进参数
            static const float EPSILON   = 1e-3;
            static const float MIN_DIST  = 0.01;
            static const int   MAX_STEPS = 128;
            static const float MAX_DIST  = 100.0;

            // 球体大小 & 重复域（3x3 网格，范围 -1..1 个 cell）
            static const float sphereRadius = 3.0;
            static const float CELL          = 10.0;
            static const float HALF_CELL     = 0.5 * CELL;

            // ==================================================================
            //  1. 相机
            // ==================================================================

            // 由 FOV 和像素坐标生成相机空间下的光线方向
            float3 rayDirection(float fieldOfView, float2 fragCoord)
            {
                float2 xy = fragCoord - _ShadertoyResolution.xy / 2.0;
                float z = (0.5 * _ShadertoyResolution.y) / tan(radians(fieldOfView) / 2.0);
                return normalize(float3(xy, -z));
            }

            // lookAt：根据相机位置、目标点、上方向构造旋转矩阵。
            // 注意 GLSL 的 mat3(a,b,c) 是按列构造，HLSL 的 float3x3(a,b,c) 是按行，
            // 因此下面用 mul(向量, 矩阵) 来做同样的「基向量线性组合」，得到正确结果。
            float3x3 LookAtMatrix(float3 camera, float3 at, float3 up)
            {
                float3 zaxis = normalize(at - camera);
                float3 xaxis = normalize(cross(zaxis, up));
                float3 yaxis = cross(xaxis, zaxis);

                return float3x3(xaxis, yaxis, -zaxis);
            }

            // ==================================================================
            //  2. 几何（SDF 光线步进）
            // ==================================================================

            float sphereSDF(float3 p, float radius)
            {
                return length(p) - radius;
            }

            // 两个点光源的位置
            float3 getLightPosition(int i)
            {
#if defined(ANIMATE_LIGHTS)
                float offset = 2.8 + 0.45 * _ShadertoyTime;
#else
                float offset = 2.8;
#endif
                if (i == 0)
                {
                    return float3(30.0 * cos(offset), 4.0, 30.0 * sin(offset));
                }
                return float3(-2.0 * cos(2.0 * offset), 12.0, -2.0 * sin(2.0 * offset));
            }

            // 光源小球体的 SDF（用于判断光线先打到光源还是场景）
            float getLightSDF(float3 p)
            {
                float d = MAX_DIST;
                d = min(MAX_DIST, sphereSDF(p - getLightPosition(0), 0.2));
                d = min(d, sphereSDF(p - getLightPosition(1), 0.2));
                return d;
            }

            // 场景 SDF：把空间按 CELL 大小重复，并且只保留中心 3x3 的球
            float getSDF(float3 p)
            {
                float3 l = float3(1.0, 0.0, 1.0);
                return sphereSDF(p - CELL * clamp(round(p / CELL), -l, l), sphereRadius);
            }

            // 光线步进。scene = true 时步进场景，否则只步进光源小球
            float distanceToScene(float3 cameraPos, float3 rayDir, float start, float end, bool scene)
            {
                float depth = start;
                float dist;

                // [loop] 防止编译器展开 128 次 SDF 迭代
                [loop]
                for (int i = 0; i < MAX_STEPS; i++)
                {
                    dist = scene
                        ? getSDF(cameraPos + depth * rayDir)
                        : getLightSDF(cameraPos + depth * rayDir);

                    if (dist < EPSILON)
                    {
                        return depth;
                    }

                    depth += dist;

                    if (depth >= end)
                    {
                        return end;
                    }
                }

                return depth;
            }

            // 四面体法线（iq 的方法），用循环避免 getSDF 被内联太多次导致编译变慢
            float3 getNormal(float3 p)
            {
                float3 n = float3(0.0, 0.0, 0.0);

                for (int i = ZERO; i < 4; i++)
                {
                    float3 e = 0.5773 * (2.0 * float3(
                        (float)(((i + 3) >> 1) & 1),
                        (float)((i >> 1) & 1),
                        (float)(i & 1)) - 1.0);

                    n += e * getSDF(p + e * EPSILON);
                }

                return normalize(n);
            }

            // 三平面映射：分别沿 X/Y/Z 采样细节纹理，再按法线权重混合
            float3 getTriplanar(float3 position, float3 normal)
            {
                float3 xaxis = SAMPLE_TEXTURE2D(_DetailTexture, sampler_LinearRepeat, DETAIL_SCALE.x * position.zy).rgb;
                float3 yaxis = SAMPLE_TEXTURE2D(_DetailTexture, sampler_LinearRepeat, DETAIL_SCALE.y * position.zx).rgb;
                float3 zaxis = SAMPLE_TEXTURE2D(_DetailTexture, sampler_LinearRepeat, DETAIL_SCALE.z * position.xy).rgb;

                float3 blending = abs(normal);
                blending = normalize(max(blending, 0.00001));
                blending = pow(blending, BLENDING_SHARPNESS);

                float b = blending.x + blending.y + blending.z;
                blending /= b;

                return xaxis * blending.x + yaxis * blending.y + zaxis * blending.z;
            }

            // 把表面点沿法线方向「挤出」细节高度（用于后面求导得到细节法线）
            float3 getDetailExtrusion(float3 p, float3 normal, float3 idx)
            {
                float m = 0.0;

                // 原版：两种球体的细节高度不同
                if (idx.x == 0.0) m = 1.0;
                if (idx.x == 1.0) m = 0.2;

                float detail = m * DETAIL_HEIGHT * length(getTriplanar(12.0 * p, normal));
                return p + detail * normal;
            }

            // 通过高度场求导得到扰动后的法线
            float3 getDetailNormal(float3 p, float3 normal, float3 idx)
            {
                float3 tangent;
                float3 bitangent;
                pixarONB(normal, tangent, bitangent);

                tangent   = normalize(tangent);
                bitangent = normalize(bitangent);

                float EPS = 1e-3;

                float3 delTangent = getDetailExtrusion(p + tangent * EPS, normal, idx) -
                                    getDetailExtrusion(p - tangent * EPS, normal, idx);

                float3 delBitangent = getDetailExtrusion(p + bitangent * EPS, normal, idx) -
                                      getDetailExtrusion(p - bitangent * EPS, normal, idx);

                return normalize(cross(delTangent, delBitangent));
            }

            // ==================================================================
            //  3. 材质（按球体所在的重复域格子来区分）
            // ==================================================================

            // 球体在 3x3 网格中的索引
            float3 getIndex(float3 p)
            {
                return 1.0 + floor((p + HALF_CELL) / CELL);
            }

            // 电介质的基础颜色（金属球会被 tintColour 覆盖）
            float3 getAlbedo(float3 p, float3 normal, float3 idx)
            {
                // 中心：白色电介质球（用来展示漫反射 IBL）
                if (idx.x == 2.0 && idx.z == 2.0) return float3(1.0, 1.0, 1.0);

                // 绿色角球
                if (idx.x == 0.0 && idx.z == 0.0) return float3(0.0625, 0.375, 0.0625);

                // 混合金属/电介质球的基础色
                if (idx.x == 0.0 && idx.z == 1.0) return float3(0.0125, 0.2625, 0.3125);

                // 天蓝色
                if (idx.x == 0.0 && idx.z == 2.0) return float3(0.1125, 0.4125, 1.0);

                // 黄黑条纹
                if (idx.x == 2.0 && idx.z == 1.0)
                {
                    return lerp(float3(0.0625, 0.0625, 0.0625),
                                float3(1.0, 0.8125, 0.125),
                                smoothstep(0.0, 0.2, sin(5.8 * p.y + 5.8 * p.z)));
                }

                // 橙色
                return float3(0.875, 0.125, 0.0);
            }

            // 金属度：0 = 电介质，1 = 金属
            float getMetalness(float3 p, float3 normal, float3 idx)
            {
                if (idx.x == 0.0 && idx.z == 1.0)
                {
                    // 混合球：用细节纹理的亮度决定哪部分是金属（产生金斑效果）
                    return length(getTriplanar(12.0 * p, normal)) > 0.4 ? 1.0 : 0.0;
                }

                // 中间一行是金属（HLSL 用 fmod）
                return fmod(idx.x, 2.0);
            }

            // 粗糙度
            float getRoughness(float3 p, float3 normal, float metalness, float3 idx)
            {
                float roughness = 0.0;

                if (idx.x == 0.0 && idx.z == 1.0)
                {
                    // 混合球：金属部分和电介质部分用不同粗糙度
                    roughness = metalness == 1.0
                        ? 0.25 * saturate(length(getTriplanar(1.0 * p, normal)))
                        : 0.5  * length(getTriplanar(12.0 * p, normal));
                }
                else if (idx.x == 1.0 && idx.z == 2.0)
                {
                    // 铜球
                    roughness = 0.3;
                }
                else
                {
                    // 其它球：沿 z 方向做粗糙度渐变
                    roughness = idx.z / 3.0;
                }

                // 避免粗糙度为 0 或 1
                return clamp(roughness, 0.05, 0.999);
            }

            // ==================================================================
            //  4. PBR / BRDF
            // ==================================================================

            // Trowbridge-Reitz（GGX）法线分布
            float distribution(float3 n, float3 h, float roughness)
            {
                float a_2 = roughness * roughness;
                return a_2 / (PI * pow(pow(dot_c(n, h), 2.0) * (a_2 - 1.0) + 1.0, 2.0));
            }

            // Schlick-Beckmann 几何项
            float geometry(float cosTheta, float k)
            {
                return cosTheta / (cosTheta * (1.0 - k) + k);
            }

            // 直接光用的 Smith 几何遮蔽（k 和 IBL 不同）
            float smiths(float NdotV, float NdotL, float roughness)
            {
                float k = pow(roughness + 1.0, 2.0) / 8.0;
                return geometry(NdotV, k) * geometry(NdotL, k);
            }

            // 各向异性 GGX 分布（Filament 版）
            float distributionAnisotropic(float NoH, float3 h, float3 t, float3 b, float at, float ab)
            {
                float ToH = dot(t, h);
                float BoH = dot(b, h);
                float a2 = at * ab;
                float3 v = float3(ab * ToH, at * BoH, a2 * NoH);
                float v2 = dot(v, v);
                float w2 = a2 / v2;
                return a2 * w2 * w2 * (1.0 / PI);
            }

            // 各向异性 Smith（Filament 版）
            float smithsAnisotropic(float at, float ab, float ToV, float BoV,
                                    float ToL, float BoL, float NoV, float NoL)
            {
                float lambdaV = NoL * length(float3(at * ToV, ab * BoV, NoV));
                float lambdaL = NoV * length(float3(at * ToL, ab * BoL, NoL));
                float v = 0.5 / (lambdaV + lambdaL);
                return saturate(v);
            }

            // Fresnel-Schlick
            float3 fresnel(float cosTheta, float3 F0)
            {
                return F0 + (1.0 - F0) * pow(1.0 - cosTheta, 5.0);
            }

            // 带粗糙度的 Fresnel（用于 IBL）
            float3 fresnelSchlickRoughness(float cosTheta, float3 F0, float roughness)
            {
                return F0 + (max(float3(1.0 - roughness, 1.0 - roughness, 1.0 - roughness), F0) - F0)
                           * pow(1.0 - cosTheta, 5.0);
            }

            // Cook-Torrance BRDF：漫反射 + 镜面反射
            float3 BRDF(float3 p, float3 n, float3 viewDir, float3 lightDir,
                        float3 albedo, float metalness, float roughness, float3 F0,
                        float3 tangent, float3 bitangent, float anisotropy,
                        float3 energyCompensation)
            {
                float3 h = normalize(viewDir + lightDir);
                float cosTheta = dot_c(h, viewDir);

                // Lambertian 漫反射
                float3 diffuse = albedo / PI;

                float D;            // 法线分布
                float3 F;           // 菲涅尔
                float V;            // 可见性项（几何项 / 分母）

                float NdotL = dot_c(lightDir, n);
                float NdotV = dot_c(viewDir, n);

                F = fresnelSchlickRoughness(cosTheta, F0, roughness);

                if (anisotropy == 0.0)
                {
                    D = distribution(n, h, roughness);
                    float G = smiths(NdotV, NdotL, roughness);
                    V = G / max(0.0001, (4.0 * NdotV * NdotL));
                }
                else
                {
                    float at = max(roughness * (1.0 + anisotropy), 0.001);
                    float ab = max(roughness * (1.0 - anisotropy), 0.001);

                    D = distributionAnisotropic(dot_c(n, h), h, tangent, bitangent, at, ab);

                    V = smithsAnisotropic(at, ab,
                                          dot_c(tangent, viewDir),
                                          dot_c(bitangent, viewDir),
                                          dot_c(tangent, lightDir),
                                          dot_c(bitangent, lightDir),
                                          dot_c(n, viewDir),
                                          dot_c(n, lightDir));
                }

                float3 specular = D * F * V * energyCompensation;

                // 金属只保留镜面，电介质保留漫反射
                float3 kD = (1.0 - F) * (1.0 - metalness);
                return kD * diffuse + specular;
            }

            // ==================================================================
            //  5. 软阴影（iq 的 raymarching 阴影）
            // ==================================================================
            float softShadow(float3 pos, float3 rayDir, float start, float end, float k)
            {
                float res   = 1.0;
                float depth = start;

                [loop]
                for (int counter = ZERO; counter < MAX_STEPS; counter++)
                {
                    float dist = getSDF(pos + rayDir * depth);

                    if (abs(dist) < EPSILON) return 0.0;
                    if (depth > end) break;

                    res = min(res, k * dist / depth);
                    depth += dist;
                }

                return res;
            }

            // ==================================================================
            //  6. IBL 采样
            // ==================================================================

            // 从 Buffer B 的三个 4x4 矩阵重建球谐辐照度
            float3 getSHIrradiance(float3 normal)
            {
                float4 n = float4(normal, 1.0);

                // Buffer B 把 R/G/B 三个通道的矩阵分别存在第 0/1/2 列的前 4 行
                float4x4 redMatrix = float4x4(
                    ST_LOAD(_BufferB, 0, 0),
                    ST_LOAD(_BufferB, 0, 1),
                    ST_LOAD(_BufferB, 0, 2),
                    ST_LOAD(_BufferB, 0, 3));

                float4x4 grnMatrix = float4x4(
                    ST_LOAD(_BufferB, 1, 0),
                    ST_LOAD(_BufferB, 1, 1),
                    ST_LOAD(_BufferB, 1, 2),
                    ST_LOAD(_BufferB, 1, 3));

                float4x4 bluMatrix = float4x4(
                    ST_LOAD(_BufferB, 2, 0),
                    ST_LOAD(_BufferB, 2, 1),
                    ST_LOAD(_BufferB, 2, 2),
                    ST_LOAD(_BufferB, 2, 3));

                // 原版公式：dot(n, M * n)。矩阵是对称的，所以行列写法等价
                float r = dot(n, mul(redMatrix, n));
                float g = dot(n, mul(grnMatrix, n));
                float b = dot(n, mul(bluMatrix, n));

                return float3(r, g, b);
            }

            // 采样 Buffer B 的 equirect 环境图（背景 / 漫反射环境）
            float3 getEnvironment(float3 rayDir, float2 scaleSize)
            {
                float2 texCoord = float2(
                    (atan2(rayDir.z, rayDir.x) / TWO_PI) + 0.5,
                     acos(rayDir.y) / PI);

                // 把 u 夹在边界内，减少接缝
                texCoord.x = clamp(texCoord.x, 1e-3, 0.999);
                texCoord *= scaleSize;

                return SAMPLE_TEXTURE2D(_BufferB, sampler_LinearClamp, texCoord).rgb;
            }

            // 采样 Buffer C 的预滤波环境图 atlas（5 个粗糙度层级插值）
            float3 getEnvironment(float3 rayDir, float roughness, float2 scaleSize)
            {
                // 5 个层级：roughness = 0.0 / 0.25 / 0.5 / 0.75 / 1.0
                float level1 = floor(1.0 + roughness * 5.0);
                level1 = max(1.0, level1);

                float level2 = min(level1 + 1.0, 5.0);

                // 每个层级在 atlas 里的宽度（1/2, 1/4, 1/8, 1/16, 1/32）
                float size1 = 1.0 / pow(2.0, level1);
                float size2 = 1.0 / pow(2.0, level2);

                // 每个层级在 atlas 里的 x 偏移 = 前面所有层级宽度之和
                float offset1 = 0.0;
                float i;
                for (i = 1.0; i < level1; i++)
                {
                    offset1 += 1.0 / pow(2.0, i);
                }
                float offset2 = offset1 + 1.0 / pow(2.0, i);

                float2 texCoord1 = float2(
                    (atan2(rayDir.z, rayDir.x) / TWO_PI) + 0.5,
                     acos(rayDir.y) / PI);
                float2 texCoord2 = texCoord1;

                // HLSL 用 frac（GLSL 是 fract）
                float f = frac(roughness * 5.0);

                // 越粗糙的层越窄，接缝夹取范围也越大
                texCoord1.x = clamp(texCoord1.x, 0.0 + level1 * 0.005, 1.0 - level1 * 0.005);
                texCoord2.x = clamp(texCoord2.x, 0.0 + level2 * 0.005, 1.0 - level2 * 0.005);

                // 映射到 atlas 里对应的 tile
                texCoord1 = float2(offset1, 0.0) + size1 * texCoord1;
                texCoord2 = float2(offset2, 0.0) + size2 * texCoord2;

                // 窗口缩放时 atlas 不重新生成，用 scaleSize 重新映射
                texCoord1 *= scaleSize;
                texCoord2 *= scaleSize;

                return lerp(
                    SAMPLE_TEXTURE2D(_BufferC, sampler_LinearClamp, texCoord1).rgb,
                    SAMPLE_TEXTURE2D(_BufferC, sampler_LinearClamp, texCoord2).rgb,
                    f);
            }

            // 采样 BRDF 积分图（Buffer C 的左上角区域）
            float2 getBRDFIntegrationMap(float2 coord, float2 scaleSize)
            {
                coord = clamp(coord, 1e-5, 0.99);

                float2 texCoord = float2(coord.x / 2.0, coord.y / 2.0 + 0.5);
                texCoord *= scaleSize;

                return SAMPLE_TEXTURE2D(_BufferC, sampler_LinearClamp, texCoord).rg;
            }

            // 各向异性反射方向（Filament 版）
            float3 getReflectedVector(float3 v, float3 n, float3 t, float3 b,
                                      float roughness, float anisotropy)
            {
                float3 anisotropyDirection = anisotropy >= 0.0 ? b : t;
                float3 anisotropicTangent  = cross(anisotropyDirection, -v);
                float3 anisotropicNormal   = cross(anisotropicTangent, anisotropyDirection);
                float3 bentNormal          = normalize(lerp(n, anisotropicNormal, abs(anisotropy)));

                return reflect(v, bentNormal);
            }

            // ==================================================================
            //  7. 单个着色点的完整光照
            // ==================================================================
            float3 getIrradiance(float3 p, float3 rayDir, float3 geoNormal, float3 idx, float2 scaleSize)
            {
                float3 I          = float3(0.0, 0.0, 0.0);
                float3 radiance   = float3(0.0, 0.0, 0.0);
                float3 lightDir   = float3(0.0, 0.0, 0.0);
                float3 vectorToLight = float3(0.0, 0.0, 0.0);

                // ---- 材质参数 ----
                float3 n         = getDetailNormal(p, geoNormal, idx);
                float3 albedo    = getAlbedo(p, n, idx);
                float  metalness = getMetalness(p, n, idx);
                float  roughness = getRoughness(p, n, metalness, idx);

                // 电介质的折射率（1.5 对应 4% 的 F0）
                float IOR = 1.5;
                float3 F0 = float3(pow(IOR - 1.0, 2.0) / pow(IOR + 1.0, 2.0),
                                   pow(IOR - 1.0, 2.0) / pow(IOR + 1.0, 2.0),
                                   pow(IOR - 1.0, 2.0) / pow(IOR + 1.0, 2.0));

                float anisotropy = 0.0;
                float3 tintColour = float3(0.0, 0.0, 0.0);

                // ---- 金属的反射颜色 ----
                if (idx.x == 1.0 && idx.z == 1.0)
                {
                    // 银
                    tintColour = float3(0.972, 0.960, 0.915);
                }
                else if (idx.x == 1.0 && idx.z == 2.0)
                {
                    // 铜：加一些深色圆斑，并开启各向异性
                    float weight = length(getTriplanar(8.0 * (p.xxx + p.yyy + p.zzz), geoNormal));
                    tintColour = saturate(0.6 + max(0.2, weight)) * float3(0.955, 0.637, 0.538);
                    anisotropy = -0.5;
                    n = geoNormal;   // 铜球不做法线扰动
                }
                else
                {
                    // 金
                    tintColour = float3(1.022, 0.782, 0.344);
                }

                // 金属：用 tintColour 覆盖 F0
                F0 = lerp(F0, tintColour, metalness);

                // ---- IBL 的 BRDF 积分图 & 能量补偿 ----
                float2 envBRDF = getBRDFIntegrationMap(
                    float2(dot_c(n, -rayDir), roughness), scaleSize);

                // Filament 的能量补偿，修正单次散射的能量损失
                float3 energyCompensation = 1.0 + F0 * (1.0 / envBRDF.y - 1.0);

                // ---- 各向异性方向 ----
                float3 tangent = float3(0.0, 0.0, 0.0);
                float3 bitangent = float3(0.0, 0.0, 0.0);

                if (anisotropy != 0.0)
                {
                    // 球面上的切向可以解析求出
                    float3 pos = p - idx * CELL;
                    tangent   = normalize(cross(float3(1.0, 1.0, 1.0), pos));
                    bitangent = normalize(cross(geoNormal, tangent));
                }

                // ---- 直接光：两个点光源 ----
#ifdef LIGHTS
                for (int i = ZERO; i < 2; i++)
                {
                    float3 position = getLightPosition(i);
                    vectorToLight   = position - p;
                    lightDir        = normalize(vectorToLight);

                    radiance = (i == 0) ? 1.5 * lightColour : 1.0 * lightColour;

                    float shadow = softShadow(p + n * EPSILON * 2.0, lightDir,
                                              MIN_DIST, length(vectorToLight), SHADOW_SHARPNESS);

                    I += shadow
                       * BRDF(p, n, -rayDir, lightDir, albedo, metalness, roughness, F0,
                              tangent, bitangent, anisotropy, energyCompensation)
                       * radiance
                       * dot_c(n, lightDir);
                }
#endif

                // ---- 漫反射 IBL（球谐） ----
                float3 F  = fresnelSchlickRoughness(dot_c(n, -rayDir), F0, roughness);
                float3 kD = (1.0 - F) * (1.0 - metalness);

                float3 irradiance = AMBIENT_STRENGTH * getSHIrradiance(n);
                float3 diffuse    = irradiance * albedo / PI;

                // ---- 高光 IBL（预滤波环境图 + BRDF LUT） ----
                float3 R;
                if (anisotropy == 0.0)
                {
                    R = reflect(rayDir, n);
                }
                else
                {
                    R = getReflectedVector(rayDir, n, tangent, bitangent, roughness, anisotropy);
                }

                float3 prefilteredColor = getEnvironment(R, roughness, scaleSize);
                float3 specular = prefilteredColor * lerp(envBRDF.xxx, envBRDF.yyy, F0);
                specular *= energyCompensation;

                float3 ambient = kD * diffuse + specular;

                // 直接光 + 间接光
                return ambient + I;
            }

            // ==================================================================
            //  8. 色调映射
            // ==================================================================
            float3 ACESFilm(float3 x)
            {
                return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
            }

            // ==================================================================
            //  9. 主函数
            // ==================================================================
            float4 Frag(ShadertoyFullscreenVaryings input, float4 svPosition : SV_POSITION) : SV_Target
            {
                float2 resolution = _ShadertoyResolution;

                // Shadertoy 的 fragCoord 原点在左下角，这里做一次转换
                float2 fragCoord = ShadertoyFragCoord(svPosition);

                // Buffer C 在 (5,5) 存了它生成时的分辨率，用于窗口缩放
                float2 atlasSize = ST_LOAD(_BufferC, 5, 5).rg;
                float2 scaleSize = 1.0 / (resolution / atlasSize);

                // 相机空间光线
                float3 rayDir = rayDirection(60.0, fragCoord);

                // ---- 相机：位置来自 Buffer A 的 (0,1) 像素 ----
                float3 cameraPos = ST_LOAD(_BufferA, 0, 1).xyz;
                float3 targetDir = -cameraPos;
                float3 up        = float3(0.0, 1.0, 0.0);

                float3x3 viewMatrix = LookAtMatrix(cameraPos, targetDir, up);

                // 相机空间 -> 世界空间（原版 mat3(xaxis,yaxis,-zaxis) * rayDir）
                rayDir = normalize(mul(rayDir, viewMatrix));

                float3 p;
                float3 col;

                // 先看看光线有没有先打到光源
                float distToLight = MAX_DIST;
#ifdef LIGHTS
                distToLight = distanceToScene(cameraPos, rayDir, MIN_DIST, MAX_DIST, false);
#endif

                // 再步进场景
                float t = distanceToScene(cameraPos, rayDir, MIN_DIST, distToLight, true);

                if (t < MAX_DIST)
                {
                    p = cameraPos + rayDir * t;

                    if (t == distToLight)
                    {
                        // 打到了光源小球
                        col = lightColour;
                    }
                    else
                    {
                        float3 normal = getNormal(p);
                        float3 idx    = getIndex(p);

                        col = EXPOSURE * getIrradiance(p, rayDir, normal, idx, scaleSize);

#ifdef TONEMAPPING
                        col = ACESFilm(col);
#endif
                    }
                }
                else
                {
                    // 背景：直接采样环境图
                    col = getEnvironment(rayDir, scaleSize);
                }

                // 调试分支
                float2 uv = fragCoord / resolution;
#ifdef DISPLAY_DIFFUSE_SH
                col = getSHIrradiance(rayDir);
#endif
#ifdef DISPLAY_ENVIRONMENT_MAP
                col = SAMPLE_TEXTURE2D(_BufferB, sampler_LinearClamp, uv * scaleSize).rgb;
#endif
#ifdef DISPLAY_SPECULAR_MAPS
                col = SAMPLE_TEXTURE2D(_BufferC, sampler_LinearClamp, uv * scaleSize).rgb;
#endif

                // 原版这里是 gamma(col) 再输出到 canvas。
                // Unity 的 Linear 色彩空间里，渲染目标会自动做 sRGB 编码，
                // 所以只在 Gamma 色彩空间的项目里才手动做 gamma。




#if defined(UNITY_COLORSPACE_GAMMA)
                col = gamma(col);
#endif

                return float4(col, 1.0);
            }
            ENDHLSL
        }
    }
}
