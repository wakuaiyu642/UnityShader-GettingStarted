
Shader "Custom/CameraMotionBlur"
{
    Properties
    {
        _BlurSize("Blur Size", Range(0, 1)) = 0.5
        _Shutter("Shutter Fraction", Range(0, 1)) = 0.5
        _MaxVelocity("Max Velocity (UV)", Range(0, 0.2)) = 0.05
    }

    SubShader
    {
        Tags { "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            ZTest Always
            ZWrite Off
            Cull Off

            HLSLPROGRAM

            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"

            // 调试开关：取消注释后把速度场画成颜色（R = 水平分量，G = 垂直分量）
            //#define DEBUG_VELOCITY

            CBUFFER_START(UnityPerMaterial)
                float _BlurSize;
                float _Shutter;
                float _MaxVelocity;
            CBUFFER_END

            float4x4 _CurrentViewProjectionMatrix;
            float4x4 _CurrentViewProjectionInverseMatrix;
            float4x4 _PreviousViewProjectionMatrix;

            // NDC（y 向上）→ 采样用 uv（方向随平台，D3D 上 y 向下）
            // 必须和 Blit.hlsl 里 GetFullScreenTriangleTexCoord 的约定保持一致，
            // 否则 uv*2-1 和矩阵算出的 NDC 会差一个 Y 翻转，产生"相机不动也存在的竖直速度"。
            float2 NDCToSampleUV(float2 ndc)
            {
            #if UNITY_UV_STARTS_AT_TOP
                return float2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
            #else
                return float2(ndc.x * 0.5 + 0.5, ndc.y * 0.5 + 0.5);
            #endif
            }

            half4 Frag(Varyings input) : SV_Target
            {
                // 当前像素的采样 uv
                float2 uv = input.texcoord;

                // 1. 采样当前像素的深度
                float depth = SampleSceneDepth(uv);

                // 2. 根据深度和当前帧逆 VP 矩阵重建世界坐标
                //    注意：这里的逆 VP 必须是 GPU 投影（reversed-Z + 与深度纹理 UV 原点一致的 Y 翻转），
                //    否则所有深度会塌缩到 2*n*f/(n+f) 附近，速度场整体失真。
                float3 worldPos = ComputeWorldSpacePosition(
                    uv,
                    depth,
                    _CurrentViewProjectionInverseMatrix
                );

                float4 worldPosH = float4(worldPos, 1.0);

                // 3. 当前帧 / 上一帧都投影一次，得到同一套约定下的 NDC
                //    （不要用 uv * 2 - 1 反推当前 NDC：Blit 的 uv 是 y 向下，和 NDC 差一个翻转）
                float4 currentClip  = mul(_CurrentViewProjectionMatrix, worldPosH);
                float4 previousClip = mul(_PreviousViewProjectionMatrix, worldPosH);

                // 4. 计算屏幕空间位移（uv 单位）
                //    w <= 0 表示该像素在两帧之间跑到了相机背后，这种点的重投影没有意义，直接给 0。
                float2 velocity = 0.0;

                if (previousClip.w > 1e-4)
                {
                    float2 currentNDC  = currentClip.xy  / currentClip.w;
                    float2 previousNDC = previousClip.xy / previousClip.w;

                    velocity = NDCToSampleUV(currentNDC) - NDCToSampleUV(previousNDC);
                }

                // 5. 限幅：近裁剪面、掠射角、相机背后的像素速度会爆掉，
                //    不限幅会把整屏拉花（表现为整块半透明重影）。
                velocity = clamp(velocity, -_MaxVelocity, _MaxVelocity);

            #ifdef DEBUG_VELOCITY
                return half4(abs(velocity.x) * 5.0, abs(velocity.y) * 5.0, 0, 1);
            #endif

                // 6. 半跨度。_Shutter = 0.5 约等于 180° 快门（半帧曝光），
                //    原来的写法跨度等于整整一帧位移，模糊长度偏大一倍。
                float2 halfSpan = velocity * _BlurSize * _Shutter;

                // 7. 屏幕上稳定的抖动（Interleaved Gradient Noise 内联版），
                //    用来打散等间距采样产生的条带。不加时间项，避免闪烁。
                float2 pixCoord = uv * _ScreenParams.xy;
                float jitter = frac(52.9829189 * frac(dot(pixCoord, float2(0.06711056, 0.00583715))));

                // 8. 沿运动方向对称采样。3 次采样跨度大时会变成 3 份硬边拷贝，
                //    这里用 10 次 + 抖动把它变成连续拖影；对称采样也避免了整幅画面被推偏。
                const int kSampleCount = 10;
                half4 color = 0;

                [unroll]
                for (int i = 0; i < kSampleCount; i++)
                {
                    float t = (i + jitter) / 10.0;      // 0..1
                    float2 sampleUV = uv + halfSpan * (2.0 * t - 1.0);

                    color += SAMPLE_TEXTURE2D_X(
                        _BlitTexture,
                        sampler_LinearClamp,
                        sampleUV
                    );
                }

                // 9. 取平均
                color /= kSampleCount;

                return color;
            }

            ENDHLSL
        }
    }
}
