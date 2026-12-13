//初始化输入数据
    void InitInputData(Varyings IN,half3 normalTS, out InputData inputData)//初始化输入数据
    {
        inputData = (InputData)0;//初始化输入数据

        inputData.positionWS = IN.posWS;//世界空间位置


        //支持法线贴图
        #if defined(_NORMALMAP) || defined(_PARALLAXMAP)
            inputData.normalWS = TransformTangentToWorld(normalTS, half3x3(IN.tangentWS.xyz, IN.bitangentWS.xyz, IN.normalWS.xyz));//世界空间法线
            half3 viewDirWS = half3(IN.normalWS.w, IN.tangentWS.w, IN.bitangentWS.w);//世界空间视图方向
        #else
            inputData.normalWS = IN.normalWS;//世界空间法线
            half3 viewDirWS = GetWorldSpaceViewDir(IN.posWS);//世界空间视图方向
        #endif

        inputData.normalWS = NormalizeNormalPerPixel(inputData.normalWS);//归一化法线贴图

        viewDirWS = SafeNormalize(viewDirWS);//归一化视图方向
        inputData.viewDirectionWS = viewDirWS;//世界空间视图方向


        //阴影坐标
        #ifdef REQUIRES_VERTEX_SHADOW_COORD_INTERPOLATOR        //如果开启顶点阴影坐标插值，就使用顶点阴影坐标
            inputData.shadowCoord = IN.shadowCoord;//阴影坐标
        #elif defined(MAIN_LIGHT_CALCULATE_SHADOWS)             //如果开启计算阴影坐标，就使用计算阴影坐标
            inputData.shadowCoord = TransformWorldToShadowCoord(IN.posWS);//阴影坐标
        #else                                                   //如果没有开启顶点阴影坐标插值和计算阴影坐标，就使用默认阴影坐标
            inputData.shadowCoord = half4(0,0,0,0);//阴影坐标
        #endif

        //顶点光照信息
        #ifdef _ADDITIONAL_LIGHTS_VERTEX
            inputData.vertexLighting = IN.fogFactorAndVertexLight.yzw;//顶点光照信息
            inputData.fogCoord = IN.fogFactorAndVertexLight.x;//雾因子
        #else
            inputData.vertexLighting = half3(0,0,0);//顶点光照信息
            inputData.fogCoord = IN.fogFactor.x;//雾因子
        #endif

        //全局光照信息
        inputData.bakedGI = SAMPLE_GI(IN.lightmapUV, IN.vertexSH, inputData.normalWS);//采样烘焙光照贴图
        inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(IN.posCS);//归一化屏幕空间UV
        inputData.shadowMask = SAMPLE_SHADOWMASK(IN.lightmapUV);//采样阴影贴图
    }