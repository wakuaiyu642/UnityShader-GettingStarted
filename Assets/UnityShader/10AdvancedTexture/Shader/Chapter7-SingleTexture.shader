Shader"Unity shaders Book/Chapter7/Single Texture"
{
    Properties
    {
        _Color("Color Tint",Color ) = (1, 1, 1, 1)//颜色 tint
        _MainTex("Main Tex", 2D) = "white"{}//主纹理
        _Specular("Specular", Color) = (1, 1, 1, 1)//高光颜色
        _Gloss("Gloss", Range(8.0, 256.0)) = 0//高光强度
    }
    SubShader
    {
        Tags{"RenderPipeline" = "UniversalPipeline"}
        Pass
        {
            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

             CBUFFER_START(UnityPerMaterial)
                half4 _Color;
                sampler2D _MainTex;
                half4 _MainTex_ST;
                half4 _Specular;
                half _Gloss;
            CBUFFER_END

            struct a2v
            {
                half4 vertex : POSITION;
                half3 normal : NORMAL;
                half4 texcoord : TEXCOORD0;
            };

            struct v2f
            {
                half4 pos : SV_POSITION;
                half3 worldNormal : TEXCOORD0;
                float3 worldPos : TEXCOORD1;
                half2 uv : TEXCOORD2;
            };

            v2f vert(a2v v)
            {
                v2f o;
                o.worldNormal = TransformObjectToWorldNormal(v.normal);//转换为世界坐标法线
                o.pos = TransformObjectToHClip(v.vertex.xyz);//转换为裁剪坐标
                o.worldPos = TransformObjectToWorld(v.vertex.xyz);//转换为世界坐标
                o.uv = TRANSFORM_TEX(v.texcoord, _MainTex);//转换为纹理坐标
                return o;
            }

            half4 frag(v2f i) : SV_Target
            {
                Light light = GetMainLight();//获取主光源
                //高光
                half3 viewDir = normalize(GetCameraPositionWS() - i.worldPos.xyz);//计算视图方向归一化后
                half3 lightDir = normalize(light.direction);//归一化光源方向
                half3 h = normalize(lightDir + viewDir);
                half3 worldNormal = normalize(i.worldNormal);
                half NdotH = saturate(dot(h, i.worldNormal));//计算NdotH
                half3 specular = _Specular.rgb * light.color * pow(NdotH, _Gloss);//计算高光

                //漫反射
                half3 albedo = tex2D(_MainTex, i.uv).rgb * _Color.rgb;//获取纹理颜色并应用颜色 tint
                half3 diffuse = light.color * albedo * saturate(dot(i.worldNormal, lightDir));//计算漫反射

                //环境光
                half3 ambient = SampleSH(i.worldNormal) * albedo;

                return half4(ambient + diffuse + specular, 1);
            }
            ENDHLSL
        }
    }
}
