
using UnityEngine;
using UnityEditor;

public class RenderCubemapWizard : ScriptableWizard
{
    public Transform renderFromPosition;//渲染位置
    public Cubemap cubemap;//渲染目标

    // 更新窗口状态
    void OnWizardUpdate()//更新窗口状态
    {
        helpString = "Select transform to render from and cubemap to render into";//帮助字符串

        isValid = renderFromPosition != null && cubemap != null;//是否有效
    }

    // 点击 Render 按钮后执行
    void OnWizardCreate()//创建 cubemap
    {
        GameObject go = new GameObject("CubemapCamera");//创建游戏对象

        go.AddComponent<Camera>();//添加相机组件

        go.transform.position = renderFromPosition.position;//设置相机位置
        go.transform.rotation = Quaternion.identity;//设置相机旋转

        go.GetComponent<Camera>().RenderToCubemap(cubemap);//渲染到 cubemap

        DestroyImmediate(go);//销毁游戏对象
    }

    // 向 Unity 顶部菜单注册命令
    [MenuItem("GameObject/Render into Cubemap")]//渲染到 cubemap
    static void RenderCubemap()
    {
        ScriptableWizard.DisplayWizard<RenderCubemapWizard>(
            "Render cubemap", "Render!");
    }
}
