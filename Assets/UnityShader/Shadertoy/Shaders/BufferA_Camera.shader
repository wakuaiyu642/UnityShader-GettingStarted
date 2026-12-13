// ============================================================================
//  Shadertoy PBR + IBL 移植 · Buffer A：相机状态 Pass
//  对应 Shadertoy 的 "Buffer A" 标签页
//
//  作用：用 RenderTexture 的前 4 个像素当作「小型状态内存」，在帧与帧之间
//        保存相机角度、鼠标位置、分辨率变化和鼠标按键状态。
//
//  像素布局（和原版完全一致）：
//    (0,0) : xy = 极坐标角度,   zw = 上一帧鼠标的归一化位置
//    (0,1) : xyz = 相机世界空间位置
//    (0,2) : x  = 分辨率是否变化的标记, yz = 当前分辨率
//    (0,3) : x  = 鼠标左键是否按下
//
//  注意：本 Pass 只写这 4 个像素，其余像素输出 (0,0,0,0)。
//        Buffer A 的「上一帧」通过 ping-pong（双缓冲）从 _PreviousBufferA 读取。
// ============================================================================

Shader "Hidden/Shadertoy/BufferA_Camera"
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
            Name "ShadertoyBufferA"

            // 全屏 Pass 不需要深度/剔除
            ZTest Always
            ZWrite Off
            Cull Off

            HLSLPROGRAM
            #pragma vertex ShadertoyFullscreenVert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "ShadertoyCommon.hlsl"

            // 上一帧的 Buffer A（由 C# 的 RendererFeature 每帧绑定）
            TEXTURE2D(_PreviousBufferA);

            // 相机到原点的距离（与原版一致）
            #define CAMERA_DIST 20.0

            float4 Frag(ShadertoyFullscreenVaryings input, float4 svPosition : SV_POSITION) : SV_Target
            {
                // 像素坐标（这里直接使用 SV_Position：Buffer 内部读写只要前后一致即可）
                int2 pixel = int2(svPosition.xy);

                float4 fragColor = float4(0.0, 0.0, 0.0, 0.0);

                // 只处理第一列、前 4 行
                if (pixel.x == 0 && pixel.y < 4)
                {
                    // ---------------- 读取上一帧状态 ----------------
                    float4 oldData        = ST_LOAD(_PreviousBufferA, 0, 0);
                    float2 oldPolarAngles = oldData.xy;   // 上一帧相机极坐标角度
                    float2 oldMouse       = oldData.zw;   // 上一帧鼠标位置（归一化）

                    float2 polarAngles = float2(0.0, 0.0);

                    // 当前鼠标位置归一化到 0~1（这样旋转速度不受分辨率影响）
                    float2 mouse = _ShadertoyMouse.xy / _ShadertoyResolution;

                    // 防止相机转到正上/正下方时出现万向节死锁
                    float angleEps = 0.01;

                    // 上一帧鼠标是否按下
                    float mouseDownLastFrame = ST_LOAD(_PreviousBufferA, 0, 3).x;

                    // 只有「现在按着」且「上一帧也按着」才旋转，
                    // 这样可以避免刚按下时产生一次跳变
                    if (_ShadertoyMouse.z > 0.0 && mouseDownLastFrame > 0.0)
                    {
                        float2 mouseMove = mouse - oldMouse;
                        // 鼠标灵敏度：水平 5，垂直 3（原版数值）
                        polarAngles = oldPolarAngles + float2(5.0, 3.0) * mouseMove;
                    }
                    else
                    {
                        polarAngles = oldPolarAngles;
                    }

                    // 水平角环绕到 [0, 2π)，垂直角夹在 (0, π)
                    polarAngles.x = modulo(polarAngles.x, 2.0 * PI - angleEps);
                    polarAngles.y = min(PI - angleEps, max(angleEps, polarAngles.y));

                    // ---------------- (0,0) 极角 + 鼠标位置 ----------------
                    if (pixel.y == 0)
                    {
                        // 前 10 帧强制初始化：水平角 = 45°，垂直角 ≈ 76.2°
                        if (_ShadertoyFrame < 10)
                        {
                            polarAngles = float2(PI / 4.0, 1.33);
                            mouse       = float2(0.0, 0.0);
                        }
                        fragColor = float4(polarAngles, mouse);
                    }

                    // ---------------- (0,1) 相机世界位置 ----------------
                    if (pixel.y == 1)
                    {
                        // 极坐标 -> 笛卡尔方向
                        float3 cameraPos = normalize(float3(
                            -cos(polarAngles.x) * sin(polarAngles.y),
                             cos(polarAngles.y),
                            -sin(polarAngles.x) * sin(polarAngles.y)));

                        fragColor = float4(CAMERA_DIST * cameraPos, 1.0);
                    }

                    // ---------------- (0,2) 分辨率变化标记 + 分辨率 ----------------
                    if (pixel.y == 2)
                    {
                        float resolutionChangeFlag = 0.0;

                        // 上一帧保存的分辨率（存在 .yz 里）
                        float2 oldResolution = ST_LOAD(_PreviousBufferA, 0, 2).yz;

                        if (any(_ShadertoyResolution != oldResolution))
                        {
                            resolutionChangeFlag = 1.0;
                        }

                        fragColor = float4(resolutionChangeFlag, _ShadertoyResolution, 1.0);
                    }

                    // ---------------- (0,3) 鼠标左键是否按下 ----------------
                    if (pixel.y == 3)
                    {
                        float down = (_ShadertoyMouse.z > 0.0) ? 1.0 : 0.0;
                        fragColor = float4(down, down, down, 1.0);
                    }
                }

                return fragColor;
            }
            ENDHLSL
        }
    }
}
