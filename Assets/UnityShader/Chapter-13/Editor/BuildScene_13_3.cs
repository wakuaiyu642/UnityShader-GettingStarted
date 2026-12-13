using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering.Universal;

// 按《Unity Shader入门精要》13.3 节（全局雾效）重构 Scene_13_3
// 数据来源：书中 Scene_13_3.unity 二进制场景解析（UnityPy）
// 结构：3 个 Plane（地板+2 墙）、Objects 空物体下挂 2 Cube + 2 Sphere、相机(Translating)、2 灯
// 材质复用 Chapter-12 下按书 9.5 节重建的 URP/Lit 标准材质
public static class BuildScene_13_3
{
    const string Root12 = "Assets/UnityShader/Chapter-12";
    const string ScenePath = "Assets/UnityShader/Chapter-13/Scene/Scene_13_3.unity";

    [MenuItem("Tools/Chapter-13/Build Scene_13_3 (Fog)")]
    public static void Build()
    {
        var cur = EditorSceneManager.GetActiveScene();
        if (cur.path != ScenePath)
        {
            if (cur.isDirty) EditorSceneManager.SaveOpenScenes();
            EditorSceneManager.OpenScene(ScenePath);
            cur = EditorSceneManager.GetActiveScene();
        }

        // 材质（12.6 时用 URP/Lit 复刻的书 9.5 节标准材质）
        var wallFloor = AssetDatabase.LoadAssetAtPath<Material>(Root12 + "/Material/Walls/Wall_1.mat"); // 灰色石砖（地板）
        var wall = AssetDatabase.LoadAssetAtPath<Material>(Root12 + "/Material/Walls/Wall_4.mat");      // 棕色砖墙
        var box = AssetDatabase.LoadAssetAtPath<Material>(Root12 + "/Material/Objects/Object_0.mat");    // 锈铁（Cube）
        var sphereA = AssetDatabase.LoadAssetAtPath<Material>(Root12 + "/Material/Objects/Object_1.mat"); // 青绿（Sphere）
        var sphereB = AssetDatabase.LoadAssetAtPath<Material>(Root12 + "/Material/Objects/Object_2.mat"); // 暗红（Sphere (1)）

        // 清理上次构建结果（保证菜单可重复执行）
        foreach (var n in new[] { "Plane", "Plane (1)", "Plane (2)", "Objects", "Point light" })
        {
            var old = GameObject.Find(n);
            if (old != null) Object.DestroyImmediate(old);
        }

        // ---- 墙体与地面（书里 3 个 Plane，scale 2 = 20x20 单位）----
        Prim(PrimitiveType.Plane, "Plane", new Vector3(0f, -1.5f, -5.3865f), new Vector3(0f, 25f, 0f), 2f, wallFloor, null);
        Prim(PrimitiveType.Plane, "Plane (2)", new Vector3(-4.1f, 1.87f, -3.55f), new Vector3(-90f, -65f, 0f), 2f, wall, null);
        Prim(PrimitiveType.Plane, "Plane (1)", new Vector3(1.75f, 1.87f, -1.38f), new Vector3(-90f, 25f, 0f), 2f, wall, null);

        // ---- Objects 空物体 + 2 Cube + 2 Sphere（书里它们都是 Objects 的子物体，用 local 坐标）----
        var objects = new GameObject("Objects").transform;
        objects.position = new Vector3(-0.03f, -0.02f, -5.56f);

        Prim(PrimitiveType.Cube, "Cube", new Vector3(-1.6f, 0f, 1.14f), new Vector3(0f, -13.14f, 0f), 3f, box, objects, local: true);
        Prim(PrimitiveType.Cube, "Cube (1)", new Vector3(2.6f, 0f, 1.71f), new Vector3(0f, -59.77f, 0f), 3f, box, objects, local: true);
        Prim(PrimitiveType.Sphere, "Sphere", new Vector3(1.24f, -0.443f, -0.72f), Vector3.zero, 2f, sphereA, objects, local: true);
        Prim(PrimitiveType.Sphere, "Sphere (1)", new Vector3(-1.57f, 2.48f, 1.11f), Vector3.zero, 2f, sphereB, objects, local: true);

        // ---- 灯光：Directional(白 1.0 软阴影) + Point light(-0.5,1.5,-3.5) 白 1.0 range10 无阴影 ----
        var dl = Object.FindAnyObjectByType<Light>();
        if (dl != null)
        {
            dl.name = "Directional Light";
            dl.transform.position = new Vector3(0f, 3f, 0f);
            dl.transform.rotation = Quaternion.Euler(50f, -30f, 0f);
            dl.type = LightType.Directional;
            dl.color = Color.white;
            dl.intensity = 1f;
            dl.shadows = LightShadows.Soft;
        }
        var pointGo = new GameObject("Point light");
        pointGo.transform.position = new Vector3(-0.5f, 1.5f, -3.5f);
        var pl = pointGo.AddComponent<Light>();
        pl.type = LightType.Point;
        pl.color = Color.white;
        pl.intensity = 1f;
        pl.range = 10f;
        pl.shadows = LightShadows.None;

        // ---- 相机：书里 pos(0,4,-11) euler(30,0,0) fov60 far20，挂 Translating 在 y=1~6 之间来回并注视 (0,-0.4,-1.5) ----
        var cam = Object.FindAnyObjectByType<Camera>();
        if (cam != null)
        {
            cam.name = "Main Camera";
            cam.transform.position = new Vector3(0f, 4f, -11f);
            cam.transform.rotation = Quaternion.Euler(30f, 0f, 0f);
            cam.fieldOfView = 60f;
            cam.nearClipPlane = 0.3f;
            cam.farClipPlane = 20f;
            cam.clearFlags = CameraClearFlags.SolidColor; // 书里去掉天空盒
            cam.backgroundColor = new Color(0.7294f, 0.7294f, 0.7294f, 1f);

            if (cam.GetComponent<UniversalAdditionalCameraData>() == null)
                cam.gameObject.AddComponent<UniversalAdditionalCameraData>();

            var existing = cam.GetComponent<Translating>();
            if (existing != null) Object.DestroyImmediate(existing);
            var tr = cam.gameObject.AddComponent<Translating>();
            tr.speed = 5f;
            tr.startPoint = new Vector3(0f, 1f, -11f);
            tr.endPoint = new Vector3(0f, 6f, -10f);
            tr.lookAt = new Vector3(0f, -0.4f, -1.5f);
            tr.pingpong = true;
        }

        EditorSceneManager.MarkSceneDirty(cur);
        EditorSceneManager.SaveScene(cur, ScenePath);
        AssetDatabase.SaveAssets();
        AssetDatabase.Refresh();
        Debug.Log("[BuildScene_13_3] done -> " + ScenePath);
    }

    static GameObject Prim(PrimitiveType type, string name, Vector3 pos, Vector3 euler, float scale,
                           Material mat, Transform parent, bool local = false)
    {
        var go = GameObject.CreatePrimitive(type);
        go.name = name;
        if (parent != null) go.transform.SetParent(parent, false);
        if (local) go.transform.localPosition = pos;
        else go.transform.position = pos;
        go.transform.rotation = Quaternion.Euler(euler);
        go.transform.localScale = Vector3.one * scale;
        var mr = go.GetComponent<MeshRenderer>();
        if (mr != null && mat != null) mr.sharedMaterial = mat;
        return go;
    }
}
