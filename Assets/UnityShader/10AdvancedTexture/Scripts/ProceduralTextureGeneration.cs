using System;
using UnityEngine;

[ExecuteAlways]
public class ProceduralTextureGeneration : MonoBehaviour
{
    #region 属性
    public Material material;
    private Texture2D m_generatedTexture;

    [SerializeField, SetProperty("textureWidth")]//纹理宽度，用于控制生成的纹理的宽度
    private int m_textureWidth = 512;
    public int textureWidth
    {
        get { return m_textureWidth; }
        set { m_textureWidth = value; _UpdateMaterial(); }
    }

    [SerializeField, SetProperty("backgroundColor")]//背景颜色，用于控制背景的颜色
    private Color m_backgroundColor = Color.white;
    public Color backgroundColor
    {
        get { return m_backgroundColor; }
        set { m_backgroundColor = value; _UpdateMaterial(); }
    }

    [SerializeField, SetProperty("circleColor")]//圆颜色，用于控制圆的颜色
    private Color m_circleColor = Color.yellow;
    public Color circleColor
    {
        get { return m_circleColor; }
        set { m_circleColor = value; _UpdateMaterial(); }
    }

    [SerializeField, SetProperty("blurFactor")]//模糊因子，用于控制模糊程度
    private float m_blurFactor = 2.0f;
    public float blurFactor
    {
        get { return m_blurFactor; }
        set { m_blurFactor = value; _UpdateMaterial(); }
    }
    #endregion

    #region 方法
    void Start()
    {
        if (material == null)
        {
            Renderer renderer = gameObject.GetComponent<Renderer>();//获取渲染器组件
            if (renderer == null)
            {
                Debug.LogWarning("Cannot find a renderer.");
                return;
            }
            material = renderer.sharedMaterial;//获取渲染器的共享材质
        }
        _UpdateMaterial();//更新材质
    }

    private void _UpdateMaterial()
    {
        if (material != null)
        {
            m_generatedTexture = _GenerateProceduralTexture();//生成过程纹理
            material.SetTexture("_MainTex", m_generatedTexture);//设置材质的主纹理为生成的纹理
        }
    }

    private Texture2D _GenerateProceduralTexture()
    {
        Texture2D proceduralTexture = new Texture2D(textureWidth, textureWidth);

        float circleInterval = textureWidth/4.0f;//圆心的间隔
        float radius = textureWidth/10.0f;//圆的半径，用于控制圆的大小
        float edgeBlur = 1.0f/blurFactor;//边缘模糊因子，用于控制边缘的模糊程度

        for (int w = 0; w < textureWidth; w++)
        {
            for (int h = 0; h < textureWidth; h++)
            {
                Color pixel = backgroundColor;//默认颜色为背景颜色
                for (int i = 0; i < 3; i++)
                {
                    for (int j = 0; j < 3; j++)
                    {
                        Vector2 circleCenter = new Vector2(circleInterval * (i + 1), circleInterval * (j + 1));//圆的中心坐标
                        float dist = Vector2.Distance(new Vector2(w, h), circleCenter) - radius;//像素到圆心的距离
                        Color color = _MixColor(circleColor, new Color(pixel.r, pixel.g, pixel.b, 0.0f), Mathf.SmoothStep(0f, 1.0f, dist * edgeBlur));//根据距离和模糊因子混合颜色
                        pixel = _MixColor(pixel, color, color.a);//与之前得到的颜色进行混合
                    }
                }
                proceduralTexture.SetPixel(w, h, pixel);//设置像素颜色
            }
        }
        proceduralTexture.Apply();//应用纹理
        return proceduralTexture;//返回生成的纹理
    }

    //书上代码清单漏印了这个函数，这里补上混合颜色的函数
    private Color _MixColor(Color color0, Color color1, float mixFactor)
    {
        Color mixColor = Color.white;
        mixColor.r = Mathf.Lerp(color0.r, color1.r, mixFactor);
        mixColor.g = Mathf.Lerp(color0.g, color1.g, mixFactor);
        mixColor.b = Mathf.Lerp(color0.b, color1.b, mixFactor);
        mixColor.a = 1.0f - mixFactor;//覆盖率存入 alpha，供上层混合使用
        return mixColor;
    }



    #endregion




}
