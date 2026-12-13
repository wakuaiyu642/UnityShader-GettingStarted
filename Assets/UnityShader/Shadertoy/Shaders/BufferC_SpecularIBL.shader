// ============================================================================
//  Shadertoy PBR + IBL 移植 · Buffer C：高光 IBL 预计算 Pass
//  对应 Shadertoy 的 "Buffer C" 标签页
//
//  作用：
//    1. 把 Buffer B 的 equirect 环境图，按不同 roughness 做 GGX 预滤波，
//       生成 5 张越来越模糊的环境图，拼成一张 atlas（图集）；
//    2. 生成 BRDF 积分图（Split-Sum 近似里的第二项），Image 里查表用。
//
//  Atlas 布局（输出 RT 的下半部分 uv.y < 0.5）：
//    左 1/2                    : roughness 0.0（原图）
//    再往右 1/4                : roughness 0.25
//    再往右 1/8                : roughness 0.5
//    再往右 1/16               : roughness 0.75
//    再往右 1/32               : roughness 1.0
//    上半部分左 1/2            : BRDF 积分图（R/G 两个通道）
//
//  输入：
//    _PreviousBufferC : 上一帧自己的输出（自反馈 / 缓存）
//    _BufferB         : Buffer B 的输出（equirect 环境图 + SH 矩阵）
// ============================================================================

Shader "Hidden/Shadertoy/BufferC_SpecularIBL"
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
            Name "ShadertoyBufferC"

            ZTest Always
            ZWrite Off
            Cull Off

            HLSLPROGRAM
            #pragma vertex ShadertoyFullscreenVert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "ShadertoyCommon.hlsl"

            TEXTURE2D(_PreviousBufferC);   // 上一帧的 Buffer C（自反馈）
            TEXTURE2D(_BufferB);           // Buffer B 的输出（equirect 环境图）

            // ------------------------------------------------------------------
            //  用方向采样 Buffer B 的 equirect 环境图
            //  level 是 mipmap 层级（ENV_FILTERING = 0 时恒为 0）
            // ------------------------------------------------------------------
            float3 getEnvironment(float3 rayDir, float level)
            {
                float2 texCoord = float2(
                    (atan2(rayDir.z, rayDir.x) / TWO_PI) + 0.5,
                     acos(rayDir.y) / PI);

                return SAMPLE_TEXTURE2D_LOD(_BufferB, sampler_LinearClamp, texCoord, level).rgb;
            }

            // ------------------------------------------------------------------
            //  Hammersley 低差异序列：用很少的采样点获得均匀分布
            //  参考：http://holger.dammertz.org/stuff/notes_HammersleyOnHemisphere.html
            // ------------------------------------------------------------------

            // 把 32 位整数的二进制位完全反转
            float radicalInverse(uint bits)
            {
                bits = (bits << 16u) | (bits >> 16u);
                bits = ((bits & 0x55555555u) << 1u) | ((bits & 0xAAAAAAAAu) >> 1u);
                bits = ((bits & 0x33333333u) << 2u) | ((bits & 0xCCCCCCCCu) >> 2u);
                bits = ((bits & 0x0F0F0F0Fu) << 4u) | ((bits & 0xF0F0F0F0u) >> 4u);
                bits = ((bits & 0x00FF00FFu) << 8u) | ((bits & 0xFF00FF00u) >> 8u);
                return float(bits) * 2.3283064365386963e-10;   // / 2^32
            }

            float2 hammersley(int i, int N)
            {
                return float2(float(i) / float(N), radicalInverse(uint(i)));
            }

            // ------------------------------------------------------------------
            //  法线空间 -> 世界空间
            // ------------------------------------------------------------------
            float3 rotateToNormal(float3 L, float3 N)
            {
                float3 tangent;
                float3 bitangent;
                pixarONB(N, tangent, bitangent);

                tangent   = normalize(tangent);
                bitangent = normalize(bitangent);

                return normalize(tangent * L.x + bitangent * L.y + N * L.z);
            }

            // ------------------------------------------------------------------
            //  GGX 重要性采样：按微表面分布生成一个半程向量 H
            // ------------------------------------------------------------------
            float3 importanceSampleGGX(float2 Xi, float3 N, float roughness)
            {
                float a = roughness * roughness;

                // 由 Xi.x 反推极角
                float cosTheta = sqrt((1.0 - Xi.x) / (1.0 + (a * a - 1.0) * Xi.x));
                float sinTheta = sqrt(1.0 - cosTheta * cosTheta);

                // Xi.y 映射到方位角
                float phi = Xi.y * TWO_PI;

                float3 L = normalize(float3(cos(phi) * sinTheta, sin(phi) * sinTheta, cosTheta));

                return rotateToNormal(L, N);
            }

            // Trowbridge-Reitz（GGX）法线分布函数
            float distribution(float NdotH, float roughness)
            {
                float a2 = roughness * roughness;
                return a2 / (PI * pow(NdotH * NdotH * (a2 - 1.0) + 1.0, 2.0));
            }

            // ------------------------------------------------------------------
            //  预滤波：对每个粗糙度，在镜面波瓣内采样环境图做加权平均
            // ------------------------------------------------------------------
            float3 getPreFilteredColour(float3 N, float roughness, int sampleCount)
            {
                // 假设观察方向 = 反射方向 = 法线方向（近似，牺牲角度相关的准确性）
                float3 R = N;
                float3 V = R;

                float  totalWeight      = 0.0;
                float3 prefilteredColor = float3(0.0, 0.0, 0.0);

                [loop]
                for (int i = ZERO; i < sampleCount; i++)
                {
                    float2 Xi = hammersley(i, sampleCount);               // 低差异采样点
                    float3 H  = importanceSampleGGX(Xi, N, roughness);    // 半程向量
                    float3 L  = normalize(reflect(-V, H));                // 光线方向

                    float NdotL = dot_c(N, L);

                    if (NdotL > 0.0)
                    {
                        float level = 0.0;

#if ENV_FILTERING == 1
                        // 根据采样概率密度估算合适的 mipmap 层级（默认关闭）
                        float NdotH = dot_c(N, H);
                        float VdotH = dot_c(V, H);

                        float pdf    = distribution(NdotH, roughness * roughness) * NdotH / (4.0 * VdotH);
                        float omegaS = 1.0 / (float(sampleCount) * pdf);       // 本次采样覆盖的立体角
                        float omegaP = 4.0 * PI / (6.0 * 512.0 * 512.0);       // 环境图一个像素的立体角
                        level = max(0.5 * log2(omegaS / omegaP) + 1.0, 0.0);
#endif

                        prefilteredColor += getEnvironment(L, level) * NdotL;
                        totalWeight      += NdotL;
                    }
                }

                return prefilteredColor / totalWeight;
            }

            // Schlick-Beckmann 几何项
            float geometry(float cosTheta, float k)
            {
                return cosTheta / (cosTheta * (1.0 - k) + k);
            }

            // Smith 双方向遮蔽（IBL 用的 k 和直接光不同）
            float smithShadowing(float NdotV, float NdotL, float roughness)
            {
                float k = (roughness * roughness) / 2.0;
                return geometry(NdotV, k) * geometry(NdotL, k);
            }

            // ------------------------------------------------------------------
            //  BRDF 积分图：横轴 N·V，纵轴 roughness
            //  返回 (A, B)，之后用 F0 * A + B 重建镜面反射
            // ------------------------------------------------------------------
            float2 integrateBRDF(float NdotV, float roughness, int sampleCount)
            {
                // BRDF LUT 与场景无关，把法线固定为 +Z 即可
                float3 N = float3(0.0, 0.0, 1.0);

                // 由 N·V 反推观察方向
                float3 V = normalize(float3(sqrt(1.0 - NdotV * NdotV), 0.0, NdotV));

                float2 result = float2(0.0, 0.0);

                [loop]
                for (int i = ZERO; i < sampleCount; i++)
                {
                    float2 Xi = hammersley(i, sampleCount);
                    float3 H  = importanceSampleGGX(Xi, N, roughness);
                    float3 L  = normalize(reflect(-V, H));

                    float NdotL = dot_c(N, L);
                    float NdotH = dot_c(N, H);
                    float VdotH = dot_c(V, H);

                    if (NdotL > 0.0)
                    {
                        float G = smithShadowing(NdotV, NdotL, roughness);
                        float S = (G * VdotH) / (NdotH * NdotV);   // 当前采样的贡献权重
                        float F = pow(1.0 - VdotH, 5.0);            // Fresnel 中随角度变化的部分

                        result.x += F * S;
                        result.y += S;
                    }
                }

                return result / float(sampleCount);
            }

            float4 Frag(ShadertoyFullscreenVaryings input, float4 svPosition : SV_POSITION) : SV_Target
            {
                float2 fragCoord = svPosition.xy;
                float2 resolution = _ShadertoyResolution;
                int2   pixel     = int2(fragCoord);

                // Buffer B 在 (4,4) 存了环境贴图的哨兵颜色
                float3 currentColour = ST_LOAD(_BufferB, 4, 4).rgb;

                // 自己上一帧在 (4,4) 也存了一份，用来判断环境贴图有没有变
                float3 storedColour = ST_LOAD(_PreviousBufferC, 4, 4).rgb;
                bool cubemapChangedFlag = any(storedColour != currentColour);

                // 第 0 帧 / 第 10 帧 / 环境变化时才重新预计算
                bool run = (_ShadertoyFrame == 0) || (_ShadertoyFrame == 10) || cubemapChangedFlag;

                if (!run)
                {
                    // 直接拷贝上一帧的结果（纹理采样会自动处理缩放）
                    return SAMPLE_TEXTURE2D(_PreviousBufferC, sampler_LinearClamp, fragCoord / resolution);
                }

                int sampleCount = (resolution.x < 2000.0) ? SAMPLE_COUNT : LOW_SAMPLE_COUNT;

                float3 col       = float3(0.0, 0.0, 0.0);
                float  factor    = 0.5;    // 当前 roughness tile 占整张图的比例
                float  roughness = 0.0;

                // ---------------- 下半部分：预滤波环境图 atlas ----------------
                if (fragCoord.y < 0.5 * resolution.y)
                {
                    // 按 x 位置选择 roughness（区间逐次减半）
                    if (fragCoord.x > 0.5 * resolution.x)    { factor = 1.0 / 4.0;  roughness = 0.25; }
                    if (fragCoord.x > 0.75 * resolution.x)   { factor = 1.0 / 8.0;  roughness = 0.5;  }
                    if (fragCoord.x > 0.875 * resolution.x)  { factor = 1.0 / 16.0; roughness = 0.75; }
                    if (fragCoord.x > 0.9375 * resolution.x) { factor = 1.0 / 32.0; roughness = 1.0;  }

                    // 把当前 tile 内的像素坐标重新映射到 [-1,1]，再转成球面方向
                    float2 texCoord = fragCoord.xy / (resolution.xy * factor);
                    float2 thetaphi = ((texCoord * 2.0) - float2(1.0, 1.0)) * float2(PI, HALF_PI);

                    float3 rayDir = float3(
                         cos(thetaphi.y) * cos(thetaphi.x),
                        -sin(thetaphi.y),
                         cos(thetaphi.y) * sin(thetaphi.x));

                    // 最左边 1/2 直接存原图（roughness = 0，不需要预滤波）
                    if (fragCoord.x < 0.5 * resolution.x)
                    {
                        col = getEnvironment(rayDir, 0.0);
                    }
                    else
                    {
                        col = getPreFilteredColour(rayDir, roughness, sampleCount);
                    }
                }
                // ---------------- 上半部分：BRDF 积分图 ----------------
                else
                {
                    if (fragCoord.x < 0.5 * resolution.x)
                    {
                        // 左上角 1/2 x 1/2 区域，映射到 [0,1] 的 (NdotV, roughness)
                        float2 brdfUV = float2(
                            2.0 * fragCoord.x / resolution.x,
                            2.0 * (fragCoord.y / resolution.y - 0.5));

                        int brdfSamples = (resolution.x < 2000.0) ? BRDF_SAMPLE_COUNT : BRDF_LOW_SAMPLE_COUNT;
                        float2 brdf = integrateBRDF(brdfUV.x, brdfUV.y, brdfSamples);
                        col = float3(brdf.x, brdf.y, 0.0);
                    }
                    // 右上角未使用，保持黑色
                }

                // ---------------- 哨兵像素 & 分辨率（供 Image 读取） ----------------
                // 注意：fragCoord 是像素中心（比如 4.5），所以要用 int2 转成整数像素再比较
                if (pixel.x == 4 && pixel.y == 4)
                {
                    col = currentColour;
                }

                if (pixel.x == 5 && pixel.y == 5)
                {
                    col = float3(resolution, 0.0);
                }

                return float4(col, 1.0);
            }
            ENDHLSL
        }
    }
}
