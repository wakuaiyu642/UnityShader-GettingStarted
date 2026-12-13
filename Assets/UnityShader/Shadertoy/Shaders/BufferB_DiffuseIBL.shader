// ============================================================================
//  Shadertoy PBR + IBL 移植 · Buffer B：漫反射 IBL（球谐）Pass
//  对应 Shadertoy 的 "Buffer B" 标签页
//
//  作用：
//    1. 把环境 Cubemap 展开成一张 equirectangular（经纬）图，整张图存进 RT，
//       供后面的 Buffer C 和 Image 使用；
//    2. 在左上角 4x4 的少量像素里，存放 RGB 三个通道各一个 4x4 的
//       球谐（SH）辐照度矩阵，Image 里乘一下就能得到任意方向的漫反射环境光。
//
//  输出 RT 的像素布局：
//    整张图        : equirect 环境图（会被下面的状态像素覆盖一小块）
//    (0..2, 0..3)  : RGB 三个通道的 SH 4x4 矩阵（每个通道一列、4 行）
//    (4,4)         : 环境 Cubemap 的哨兵颜色（用于检测环境贴图是否变化）
//    (5,5)         : 生成时的分辨率（Image 用它来适配窗口缩放）
//
//  输入：
//    _PreviousBufferB    : 上一帧自己的输出（自反馈 / 缓存）
//    _EnvironmentCubemap : 环境 Cubemap（对应 Shadertoy 的 iChannel2）
// ============================================================================

Shader "Hidden/Shadertoy/BufferB_DiffuseIBL"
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
            Name "ShadertoyBufferB"

            ZTest Always
            ZWrite Off
            Cull Off

            HLSLPROGRAM
            #pragma vertex ShadertoyFullscreenVert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "ShadertoyCommon.hlsl"

            // 上一帧的 Buffer B（自反馈）
            TEXTURE2D(_PreviousBufferB);

            // 环境 Cubemap（注意：Unity 里需要关闭 sRGB 导入，让采样值保持 gamma 空间，
            // 因为下面 getRadiance() 会主动做 inv_gamma 转线性）
            TEXTURECUBE(_EnvironmentCubemap);

            // -------------------- 球谐常量 --------------------
            // 论文 [1] 公式 12 里的常数 cn
            static const float c1 = 0.429043;
            static const float c2 = 0.511664;
            static const float c3 = 0.743125;
            static const float c4 = 0.886227;
            static const float c5 = 0.247708;

            // 前 9 个球谐基函数的常数项（公式 3）
            static const float Y00 = 0.282095;
            static const float Y1n = 0.488603;  // 3 个方向相关项共用
            static const float Y2n = 1.092548;  // 3 个方向相关项共用
            static const float Y20 = 0.315392;
            static const float Y22 = 0.546274;

            // ------------------------------------------------------------------
            //  采样环境光：Cube -> gamma 转线性 -> 加一点 bloom
            // ------------------------------------------------------------------
            float3 getRadiance(float3 dir)
            {
                // Shadertoy 的贴图是 gamma 空间存储的，光照计算前先转线性
                float3 col = inv_gamma(SAMPLE_TEXTURECUBE(_EnvironmentCubemap, sampler_LinearClamp, dir).rgb);

                // 给环境加一点「高光溢出」，让亮的更亮（原版技巧）
                col += 0.5 * pow(col, float3(2.0, 2.0, 2.0));

                return col;
            }

            // ------------------------------------------------------------------
            //  根据行号取出 SH 矩阵的某一行
            //  9 个球谐系数会组合成一个对称的 4x4 矩阵（见论文公式 12）。
            //  原版按 GLSL 的列优先写，但矩阵是对称的，这里按行写结果完全相同。
            // ------------------------------------------------------------------
            float4 BuildSHMatrixRow(int row,
                                    float L00, float L1_1, float L10, float L11,
                                    float L2_2, float L2_1, float L20, float L21, float L22)
            {
                float4 r0 = float4(c1 * L22,  c1 * L2_2, c1 * L21,  c2 * L11);
                float4 r1 = float4(c1 * L2_2, -c1 * L22, c1 * L2_1, c2 * L1_1);
                float4 r2 = float4(c1 * L21,  c1 * L2_1, c3 * L20,  c2 * L10);
                float4 r3 = float4(c2 * L11,  c2 * L1_1, c2 * L10,  c4 * L00 - c5 * L20);

                if (row == 0) return r0;
                if (row == 1) return r1;
                if (row == 2) return r2;
                return r3;
            }

            float4 Frag(ShadertoyFullscreenVaryings input, float4 svPosition : SV_POSITION) : SV_Target
            {
                int2 pixel = int2(svPosition.xy);

                // 用固定方向 (1,1,1) 的 Cubemap 采样值当作「哨兵」，
                // 和上一帧保存在 (4,4) 的值比较，就能知道环境贴图是否被换掉。
                float3 currentColour = SAMPLE_TEXTURECUBE(_EnvironmentCubemap, sampler_LinearClamp, float3(1.0, 1.0, 1.0)).rgb;

                float3 storedColour = ST_LOAD(_PreviousBufferB, 4, 4).rgb;
                bool cubemapChangedFlag = any(storedColour != currentColour);

                // 第 0 帧或环境贴图变化时才需要真正重算（很贵）
                bool run = (_ShadertoyFrame == 0) || cubemapChangedFlag;

                if (!run)
                {
                    // 直接复用上一帧结果
                    return ST_LOAD(_PreviousBufferB, pixel.x, pixel.y);
                }

                float4 col = float4(0.0, 0.0, 0.0, 0.0);

                // ---------------- 1) 把 Cubemap 展开成 equirect 经纬图 ----------------
                {
                    float2 texCoord = svPosition.xy / _ShadertoyResolution;
                    float2 thetaphi = ((texCoord * 2.0) - float2(1.0, 1.0)) * float2(PI, HALF_PI);

                    // 极坐标 -> 球面方向（注意 y 取反，和采样时的公式对应）
                    float3 rayDir = float3(
                         cos(thetaphi.y) * cos(thetaphi.x),
                        -sin(thetaphi.y),
                         cos(thetaphi.y) * sin(thetaphi.x));

                    col = float4(getRadiance(rayDir), 1.0);

                    // 防止颜色为 0：后面的除法 / log 对 0 很敏感
                    col.x = max(col.x, 1e-5);
                    col.y = max(col.y, 1e-5);
                    col.z = max(col.z, 1e-5);
                }

                // ---------------- 2) 计算球谐系数并写入 4x4 矩阵 ----------------
                // 注意：原版这里的条件是 x < 4.0（代码里自己标了 BUG），
                // Image 只读取 0~2 三列，所以照抄即可。
                if (svPosition.x < 4.0 && svPosition.y < 4.0)
                {
                    // 九个系数，每个都是 float3（RGB 各一套）
                    float3 L00  = float3(0.0, 0.0, 0.0);
                    float3 L1_1 = float3(0.0, 0.0, 0.0);
                    float3 L10  = float3(0.0, 0.0, 0.0);
                    float3 L11  = float3(0.0, 0.0, 0.0);
                    float3 L2_2 = float3(0.0, 0.0, 0.0);
                    float3 L2_1 = float3(0.0, 0.0, 0.0);
                    float3 L20  = float3(0.0, 0.0, 0.0);
                    float3 L21  = float3(0.0, 0.0, 0.0);
                    float3 L22  = float3(0.0, 0.0, 0.0);

                    // 用 Fibonacci 螺旋在球面上取均匀分布的方向
                    float phi = PI * (3.0 - sqrt(5.0));   // 黄金角

                    // 分辨率较低时多采一些，避免窗口很大时这个 Pass 太慢
                    float sampleCount = (_ShadertoyResolution.x < 2000.0) ? SH_SAMPLE_COUNT : SH_LOW_SAMPLE_COUNT;

                    // [loop] 强制编译器保留循环（不要展开），否则 1024 次迭代会展开失败
                    [loop]
                    for (float i = float(ZERO); i < sampleCount; i++)
                    {
                        // y 从 1 降到 -1，radius 是对应纬度的圆半径
                        float y = 1.0 - (i / sampleCount) * 2.0;
                        float radius = sqrt(1.0 - y * y);

                        // 黄金角递增
                        float theta = phi * i;

                        float x = cos(theta) * radius;
                        float z = sin(theta) * radius;

                        // 该次采样的球面方向
                        float3 dir = normalize(float3(x, y, z));

                        // 环境在该方向上的辐照度
                        float3 radiance = getRadiance(dir);

                        // 按球谐基函数加权累加
                        L00  += radiance * Y00;
                        L1_1 += radiance * Y1n * dir.y;
                        L10  += radiance * Y1n * dir.z;
                        L11  += radiance * Y1n * dir.x;
                        L2_2 += radiance * Y2n * dir.x * dir.y;
                        L2_1 += radiance * Y2n * dir.y * dir.z;
                        L20  += radiance * Y20 * (3.0 * pow(dir.z, 2.0) - 1.0);
                        L21  += radiance * Y2n * dir.x * dir.z;
                        L22  += radiance * Y22 * (pow(dir.x, 2.0) - pow(dir.y, 2.0));
                    }

                    // 球面积分系数：把离散求和变成积分近似（球表面积 4π）
                    float factor = 4.0 * PI / sampleCount;

                    L00  *= factor;
                    L1_1 *= factor;
                    L10  *= factor;
                    L11  *= factor;
                    L2_2 *= factor;
                    L2_1 *= factor;
                    L20  *= factor;
                    L21  *= factor;
                    L22  *= factor;

                    // 当前像素负责矩阵的第几行
                    int row = int(svPosition.y - 0.5);

                    // 三列分别存 R / G / B 三个通道的矩阵
                    if (pixel.x == 0)
                    {
                        col = BuildSHMatrixRow(row, L00.r, L1_1.r, L10.r, L11.r, L2_2.r, L2_1.r, L20.r, L21.r, L22.r);
                    }
                    else if (pixel.x == 1)
                    {
                        col = BuildSHMatrixRow(row, L00.g, L1_1.g, L10.g, L11.g, L2_2.g, L2_1.g, L20.g, L21.g, L22.g);
                    }
                    else if (pixel.x == 2)
                    {
                        col = BuildSHMatrixRow(row, L00.b, L1_1.b, L10.b, L11.b, L2_2.b, L2_1.b, L20.b, L21.b, L22.b);
                    }
                }

                // ---------------- 3) 哨兵像素 & 分辨率 ----------------
                if (pixel.x == 4 && pixel.y == 4)
                {
                    col = float4(SAMPLE_TEXTURECUBE(_EnvironmentCubemap, sampler_LinearClamp, float3(1.0, 1.0, 1.0)).rgb, 1.0);
                }

                if (pixel.x == 5 && pixel.y == 5)
                {
                    col = float4(_ShadertoyResolution, 0.0, 1.0);
                }

                return col;
            }
            ENDHLSL
        }
    }
}
