

    #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/ParallaxMapping.hlsl"
    #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/SurfaceInput.hlsl"

    TEXTURE2D(_MetallicSpecGlossMap);// 金属度、镜面反射、粗糙度贴图
    SAMPLER(sampler_MetallicSpecGlossMap);// 金属度、镜面反射、粗糙度贴图采样器

    TEXTURE2D(_OcclusionMap);// 环境光遮蔽贴图
    SAMPLER(sampler_OcclusionMap);// 环境光遮蔽贴图采样器

    TEXTURE2D(_ParallaxMap);// 视差贴图
    SAMPLER(sampler_ParallaxMap);// 视差贴图采样器

    //采样镜面贴图（官方源码）
    /*half4 SampleSpecularSmoothness(float2 uv, half alpha, half4 specColor, TEXTURE2D_PARAM(specMap, sampler_specMap))//把smoothness贴图和specular贴图混合起来
    {
        half4 specularSmoothness = half4(0.0h, 0.0h, 0.0h, 1.0h);
        #ifdef _SPECGLOSSMAP
            specularSmoothness = SAMPLE_TEXTURE2D(specMap, sampler_specMap, uv) * specColor;
        #elif defined(_SPECULAR_COLOR)
            specularSmoothness = specColor;
        #endif

        #ifdef _GLOSSINESS_FROM_BASE_ALPHA
            specularSmoothness.a = alpha;
        #endif

        return specularSmoothness;
    }*/

    half4 SampleMetallicSpecGloss(float2 uv, half albedoAlpha)//采样金属度、镜面反射、粗糙度贴图
    {
        half4 specGloss;
        #ifdef _METALLICSPECGLOSSMAP//如果开启了金属度、镜面反射、粗糙度贴图
            specGloss = SAMPLE_TEXTURE2D(_MetallicSpecGlossMap, sampler_MetallicSpecGlossMap, uv);
        #ifdef _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            specGloss.a = albedoAlpha * _Smoothness;
        #else
            specGloss.a *= _Smoothness;
        #endif

        #else
        #if _SPECULAR_SETUP
            specGloss.rgb = _SpecColor.rgb;
        #else
            specGloss.rgb = _Metallic.rrr;
        #endif

        #ifdef _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            specGloss.a = albedoAlpha * _Smoothness;
        #else
            specGloss.a = _Smoothness;
        #endif
        #endif
        return specGloss;
    }



    half SampleOcclusion(float2 uv)
    {
        #ifdef _OCCLUSIONMAP            //如果开启了环境光遮蔽
            #if defined(SHADER_API_GLES)    //如果是GLES平台
                return  SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g;
            #else                            //如果不是GLES平台
                half occ = SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g;
                return LerpWhiteTo(occ, _OcclusionStrength);
            #endif
        #else                            //如果没有开启环境光遮蔽
            return 1.0;
        #endif
    }

    //初始化表面数据（官方源码）
    void InitSurfaceData(Varyings IN, out SurfaceData surfaceData)//初始化表面数据（官方源码）
    {
        surfaceData = (SurfaceData)0;//初始化表面数据
        /*half4 baseMap = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap,IN.uv);//采样基础贴图
        #ifdef _ALPHATEST_ON
            clip(baseMap.a - _Cutoff);
        #endif

        half3 diffuse = baseMap.rgb * _BaseColor.rgb * IN.color.rgb;//计算漫反射颜色*/

        #ifdef _PARALLAXMAP
            half3 viewDirWS = GetWorldSpaceViewDir(IN.posWS);//世界空间视图方向
            half3 viewDirTS = GetViewDirectionTangentSpace(IN.tangentWS, IN.normalWS.xyz, viewDirWS);//切线空间视图方向
            IN.uv += ParallaxMapping(TEXTURE2D_ARGS(_ParallaxMap, sampler_ParallaxMap), viewDirTS, _ParallaxDepth, IN.uv);//视差映射
        #endif



        half4 albedoAlpha = SampleAlbedoAlpha(IN.uv, _BaseMap, sampler_BaseMap);

        surfaceData.alpha = Alpha(albedoAlpha.a, _BaseColor, _Cutoff);
        surfaceData.albedo = albedoAlpha.rgb * _BaseColor.rgb * IN.color.rgb;//计算漫反射颜色

        surfaceData.normalTS = SampleNormal(IN.uv, _BumpMap, sampler_BumpMap);//采样法线贴图
        surfaceData.emission = SampleEmission(IN.uv, _EmissionColor.rgb, _EmissionMap, sampler_EmissionMap);//采样发光贴图
        surfaceData.occlusion = SampleOcclusion(IN.uv);//采样环境光遮挡贴图

        half4 specGloss = SampleMetallicSpecGloss(IN.uv, albedoAlpha.a);//采样镜面贴图
        #ifdef _SPECULAR_SETUP          //如果开启了镜面贴图
            surfaceData.metallic = 1.0h;//金属度贴图
            surfaceData.specular = specGloss.rgb;//镜面贴图
        #else
            surfaceData.metallic = specGloss.r;//金属度贴图
            surfaceData.specular = half3(0.0h, 0.0h, 0.0h);//镜面贴图
        #endif

        /*half4 specular = SampleSpecularSmoothness(IN.uv, baseMap.a, _SpecColor, TEXTURE2D_ARGS(_MetallicSpecGlossMap, sampler_MetallicSpecGlossMap));//采样镜面贴图
        surfaceData.specular = specular.rgb;*/
        surfaceData.smoothness = specGloss.a;//平滑度贴图
    }