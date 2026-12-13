#ifndef SHADERTOY_PBR_COMMON_INCLUDED
#define SHADERTOY_PBR_COMMON_INCLUDED

// ============================================================================
//  Shadertoy PBR + IBL 移植 · 公共头文件
//  对应 Shadertoy 的 "Common" 标签页
//
//  原 Shader  : https://www.shadertoy.com/view/3tlBW7   (作者: al-ro, 2021)
//  目标环境   : Unity 6 (6000.6.4f1) + URP 17.6 (Render Graph)
//
//  本文件只放「所有 Pass 都会用到」的东西：
//    1. 数学常量与可调宏
//    2. 全局帧数据（iTime / iFrame / iResolution / iMouse）
//    3. 全屏三角形的顶点着色器
//    4. 一些通用小函数（dot_c / pixarONB / gamma / inv_gamma / modulo）
// ============================================================================


// ---------------------------------------------------------------------------
//  1. 常量与宏（数值与 Shadertoy Common tab 完全一致）
// ---------------------------------------------------------------------------

#ifndef PI
#define PI 3.14159
#endif

#ifndef TWO_PI
#define TWO_PI (2.0 * PI)
#endif

#ifndef HALF_PI
#define HALF_PI (0.5 * PI)
#endif

#define GAMMA 2.2
#define INV_GAMMA (1.0 / GAMMA)

// 是否对预滤波环境贴图做 mipmap 采样（原版默认关闭，保持 0 以还原效果）
#define ENV_FILTERING 0

// 球谐系数计算时的采样数（Buffer B 使用）
#define SH_SAMPLE_COUNT 1024.0
#define SH_LOW_SAMPLE_COUNT 128.0

// BRDF 积分图采样数（Buffer C 使用）
#define BRDF_SAMPLE_COUNT 1024
#define BRDF_LOW_SAMPLE_COUNT 128

// 预滤波环境贴图采样数（Buffer C 使用）
#define SAMPLE_COUNT 1024
#define LOW_SAMPLE_COUNT 128

// ZERO 是 Shadertoy 防止编译器把 for 循环展开的小技巧：
// 运行时它的值恒为 0，但编译器无法在编译期证明 iFrame >= 0，因此不会展开循环。
#define ZERO (min(_ShadertoyFrame, 0))


// ---------------------------------------------------------------------------
//  2. 全局帧数据（由 C# 每帧写入，相当于 Shadertoy 的 iTime / iFrame 等）
// ---------------------------------------------------------------------------

int    _ShadertoyFrame;        // 当前帧序号        <-> iFrame
float  _ShadertoyTime;         // 当前时间（秒）    <-> iTime
float2 _ShadertoyResolution;   // 像素分辨率        <-> iResolution.xy
float4 _ShadertoyMouse;        // xy = 鼠标像素坐标, z = 左键是否按下  <-> iMouse


// ---------------------------------------------------------------------------
//  3. 全屏三角形顶点着色器
//     URP Render Graph 里用 DrawProcedural(3 个顶点) 画满屏幕，
//     比额外挂一个 Quad 物体更轻量。
// ---------------------------------------------------------------------------

struct ShadertoyFullscreenVaryings
{
    float4 positionCS : SV_POSITION;
};

ShadertoyFullscreenVaryings ShadertoyFullscreenVert(uint vertexID : SV_VertexID)
{
    ShadertoyFullscreenVaryings output;
    output.positionCS = GetFullScreenTriangleVertexPosition(vertexID);
    return output;
}

// Unity 的 SV_Position 在这条「写入相机颜色 + 最终 Blit」的链路里，
// 已经是 0 在屏幕底部、Y 向上的坐标；而 Shadertoy 的 fragCoord 也是左下角原点，
// 两者方向一致，所以这里直接返回像素坐标，不需要翻转。
float2 ShadertoyFragCoord(float4 svPosition)
{
    return svPosition.xy;
}


// ---------------------------------------------------------------------------
//  4. 通用小函数
// ---------------------------------------------------------------------------

// 点积 + 下限保护：法线贴图可能让 N·V 变成负数，
// 直接参与 PBR 会产生负辐射度（黑色条纹），所以夹到一个极小正数。
const float minDot = 1e-5;

float dot_c(float3 a, float3 b)
{
    return max(dot(a, b), minDot);
}

// 从一个法线构造正交基（Pixar 的 ONB 论文算法）
// https://graphics.pixar.com/library/OrthonormalB/paper.pdf
void pixarONB(float3 n, out float3 b1, out float3 b2)
{
    float sign_ = n.z >= 0.0 ? 1.0 : -1.0;
    float a = -1.0 / (sign_ + n.z);
    float b = n.x * n.y * a;
    b1 = float3(1.0 + sign_ * n.x * n.x * a, sign_ * b, -sign_ * n.x);
    b2 = float3(b, sign_ + n.y * n.y * a, -n.y);
}

// 线性颜色 -> gamma 空间（Shadertoy 最后输出到 canvas 时要做）
float3 gamma(float3 col)
{
    return pow(col, float3(INV_GAMMA, INV_GAMMA, INV_GAMMA));
}

// gamma 空间 -> 线性颜色（Shadertoy 的贴图是 gamma 空间存储的）
float3 inv_gamma(float3 col)
{
    return pow(col, float3(GAMMA, GAMMA, GAMMA));
}

// 永远返回 [0, n) 范围内的值（C 的 fmod 对负数会返回负数）
// 注意：HLSL 没有 GLSL 的 mod()，要用 fmod()，这里组合一次把负数也修正回来
float modulo(float m, float n)
{
    return fmod(fmod(m, n) + n, n);
}

// 读取某个整数像素的值（对应 GLSL 的 texelFetch）
#define ST_LOAD(tex, x, y) (tex).Load(int3((x), (y), 0))

#endif // SHADERTOY_PBR_COMMON_INCLUDED
