using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering.Universal;

// 按《Unity Shader入门精要》12.6 节重构 Scene_12_6
// 数据来源：书中 Scene_12_6.unity 二进制场景解析（UnityPy）+ 书 9.5 节材质参数
public static class BuildScene_12_6
{
    const string Root = "Assets/UnityShader/Chapter-12";
    const string Tex = Root + "/Texture";
    const string Mat = Root + "/Material";
    const string ScenePath = Root + "/Scene/Scene_12_6.unity";

    [MenuItem("Tools/Chapter-12/Build Scene_12_6 (Motion Blur)")]
    public static void Build()
    {
        AssetDatabase.Refresh();

        // ---- 贴图导入：法线贴图类型（否则接到 _BumpMap 上会报错）----
        SetNormal(Tex + "/Walls/Wall01_Normal.tga");
        SetNormal(Tex + "/Walls/Wall02_Normal.png");
        SetNormal(Tex + "/Walls/Wall03_Normal.jpg");
        SetNormal(Tex + "/Walls/Wall05_Normal.png");
        SetNormal(Tex + "/Objects/Box_Normal.png");
        SetNormal(Tex + "/Objects/Sphere_Normal.JPG");

        EnsureFolder(Mat + "/Walls");
        EnsureFolder(Mat + "/Objects");

        // ---- 材质（URP Lit 复刻书里 9.5 节的 BumpedDiffuse / BumpedSpecular）----
        // 参数：书材质 _Color 全白（颜色由贴图决定）、_MainTex/_BumpMap 平铺、_Gloss 高光
        var w0 = Lit(Mat + "/Walls/Wall_0.mat", Tex + "/Walls/Wall01_Diffuse.tga", Tex + "/Walls/Wall01_Normal.tga", 1f, 0.55f, Color.white);
        var w1 = Lit(Mat + "/Walls/Wall_1.mat", Tex + "/Walls/Wall02_Diffuse.png", Tex + "/Walls/Wall02_Normal.png", 10f, 0.10f, Color.white);
        var w2 = Lit(Mat + "/Walls/Wall_2.mat", Tex + "/Walls/Wall03_Diffuse.jpg", Tex + "/Walls/Wall03_Normal.jpg", 1f, 0.85f, Color.white);
        var w3 = Lit(Mat + "/Walls/Wall_3.mat", Tex + "/Walls/Wall04_Diffuse.jpg", null, 3f, 0.20f, Color.white);
        var w4 = Lit(Mat + "/Walls/Wall_4.mat", Tex + "/Walls/Wall05_Diffuse.png", Tex + "/Walls/Wall05_Normal.png", 1f, 0.85f, Color.white);

        var o0 = Lit(Mat + "/Objects/Object_0.mat", Tex + "/Objects/Box_Diffuse.png", Tex + "/Objects/Box_Normal.png", 1f, 0.20f, Color.white);
        Lit(Mat + "/Objects/Object_1.mat", null, null, 1f, 0.20f, new Color(0.3205f, 0.5588f, 0.5292f, 1f));
        Lit(Mat + "/Objects/Object_2.mat", null, null, 1f, 0.20f, new Color(0.6220f, 0.3098f, 0.3098f, 1f));
        Lit(Mat + "/Objects/Object_3.mat", null, null, 1f, 0.20f, new Color(0.8471f, 0.5529f, 0.4235f, 1f));
        Lit(Mat + "/Objects/Object_4.mat", null, null, 1f, 0.20f, new Color(1.0000f, 0.9740f, 0.5280f, 1f));

        // ---- 场景 ----
        var cur = EditorSceneManager.GetActiveScene();
        if (cur.isDirty) EditorSceneManager.SaveOpenScenes();

        var scene = EditorSceneManager.NewScene(NewSceneSetup.DefaultGameObjects, NewSceneMode.Single);

        // 整理根节点
        var root = new GameObject("Scene_12_6").transform;
        root.position = Vector3.zero;

        // 地板：书里 Plane (0,-1.13,-5.3865) rot(0,25,0) scale 2，材质 Wall_1（灰色石砖，10x10 平铺）
        var floor = Prim(PrimitiveType.Plane, "Plane", new Vector3(0f, -1.13f, -5.3865f), new Vector3(0f, 25f, 0f), 2f, w1, root);
        // 左墙：Plane (2) (-4.1,1.87,-3.55) rot(-90,-65,0) scale 2，材质 Wall_4（棕色砖墙）
        var wallL = Prim(PrimitiveType.Plane, "Plane (2)", new Vector3(-4.1f, 1.87f, -3.55f), new Vector3(-90f, -65f, 0f), 2f, w4, root);
        // 右墙：Plane (1) (1.75,1.87,-1.38) rot(-90,25,0) scale 2，材质 Wall_4
        var wallR = Prim(PrimitiveType.Plane, "Plane (1)", new Vector3(1.75f, 1.87f, -1.38f), new Vector3(-90f, 25f, 0f), 2f, w4, root);

        // 4 个立方体：书里均挂 Rotating.cs（speed=200），材质 Object_0（Box 锈铁贴图）
        Prim(PrimitiveType.Cube, "Cube", new Vector3(2.73f, 1.08f, -3.81f), new Vector3(-50.99f, -23.14f, 31.14f), 1.1329f, o0, root, rotSpeed: 200f);
        Prim(PrimitiveType.Cube, "Cube (1)", new Vector3(-0.18f, -0.25f, -5.67f), new Vector3(-40.88f, -31.80f, 51.54f), 1.1248f, o0, root, rotSpeed: 200f);
        Prim(PrimitiveType.Cube, "Cube (2)", new Vector3(-1.25f, 3.02f, -2.11f), new Vector3(-53.17f, -14.59f, 32.17f), 1.0988f, o0, root, rotSpeed: 200f);
        Prim(PrimitiveType.Cube, "Cube (3)", new Vector3(-2.69f, 1.00f, -4.37f), new Vector3(-43.96f, -43.18f, -37.11f), 1.0682f, o0, root, rotSpeed: 200f);

        // ---- 灯光（书：Directional 白 1.0 软阴影；Point light (-0.5,1.5,-3.5) 白 1.0 range 10 无阴影）----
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
        pointGo.transform.SetParent(root);
        pointGo.transform.position = new Vector3(-0.5f, 1.5f, -3.5f);
        var pl = pointGo.AddComponent<Light>();
        pl.type = LightType.Point;
        pl.color = Color.white;
        pl.intensity = 1f;
        pl.range = 10f;
        pl.shadows = LightShadows.None;

        // ---- 相机（书：pos(0,1,-10) fov60 near0.3 far20 白色偏暖背景，挂 Translating 来回移动）----
        var cam = Object.FindAnyObjectByType<Camera>();
        if (cam != null)
        {
            cam.name = "Main Camera";
            cam.transform.position = new Vector3(0f, 1f, -10f);
            cam.transform.rotation = Quaternion.identity;
            cam.fieldOfView = 60f;
            cam.nearClipPlane = 0.3f;
            cam.farClipPlane = 20f;
            cam.clearFlags = CameraClearFlags.SolidColor;
            cam.backgroundColor = new Color(0.9176f, 0.8549f, 0.7569f, 1f);

            if (cam.GetComponent<UniversalAdditionalCameraData>() == null)
                cam.gameObject.AddComponent<UniversalAdditionalCameraData>();

            var tr = cam.gameObject.AddComponent<Translating>();
            tr.speed = 5f;
            tr.startPoint = new Vector3(-5f, 1f, -8f);
            tr.endPoint = new Vector3(5f, 1f, -8f);
            tr.lookAt = new Vector3(-1.25f, 1f, -2f);
            tr.pingpong = true;
        }

        // ---- 保存 ----
        EditorSceneManager.MarkSceneDirty(scene);
        EditorSceneManager.SaveScene(scene, ScenePath);
        AssetDatabase.SaveAssets();
        AssetDatabase.Refresh();
        Debug.Log("[BuildScene_12_6] done -> " + ScenePath);
    }

    static GameObject Prim(PrimitiveType type, string name, Vector3 pos, Vector3 euler, float scale,
                           Material mat, Transform parent, float rotSpeed = 0f)
    {
        var go = GameObject.CreatePrimitive(type);
        go.name = name;
        go.transform.SetParent(parent, false);
        go.transform.position = pos;
        go.transform.rotation = Quaternion.Euler(euler);
        go.transform.localScale = Vector3.one * scale;
        var mr = go.GetComponent<MeshRenderer>();
        if (mr != null && mat != null) mr.sharedMaterial = mat;
        if (rotSpeed > 0f)
        {
            var r = go.AddComponent<Rotating>();
            r.speed = rotSpeed;
        }
        return go;
    }

    static Material Lit(string path, string diffPath, string normPath, float tiling, float smoothness, Color color)
    {
        var shader = Shader.Find("Universal Render Pipeline/Lit");
        var mat = AssetDatabase.LoadAssetAtPath<Material>(path);
        if (mat == null)
        {
            mat = new Material(shader);
            AssetDatabase.CreateAsset(mat, path);
        }
        mat.shader = shader;

        var diff = string.IsNullOrEmpty(diffPath) ? null : AssetDatabase.LoadAssetAtPath<Texture2D>(diffPath);
        var norm = string.IsNullOrEmpty(normPath) ? null : AssetDatabase.LoadAssetAtPath<Texture2D>(normPath);

        mat.SetTexture("_BaseMap", diff);
        mat.SetTextureScale("_BaseMap", new Vector2(tiling, tiling));
        mat.SetTextureOffset("_BaseMap", Vector2.zero);
        mat.SetColor("_BaseColor", color);
        mat.SetFloat("_Metallic", 0f);
        mat.SetFloat("_Smoothness", smoothness);

        if (norm != null)
        {
            mat.SetTexture("_BumpMap", norm);
            mat.SetFloat("_BumpScale", 1f);
            mat.EnableKeyword("_NORMALMAP");
        }
        else
        {
            mat.SetTexture("_BumpMap", null);
            mat.DisableKeyword("_NORMALMAP");
        }

        EditorUtility.SetDirty(mat);
        return mat;
    }

    static void SetNormal(string path)
    {
        var imp = AssetImporter.GetAtPath(path) as TextureImporter;
        if (imp == null || imp.textureType == TextureImporterType.NormalMap) return;
        imp.textureType = TextureImporterType.NormalMap;
        imp.SaveAndReimport();
    }

    static void EnsureFolder(string path)
    {
        if (AssetDatabase.IsValidFolder(path)) return;
        var parent = System.IO.Path.GetDirectoryName(path).Replace('\\', '/');
        var name = System.IO.Path.GetFileName(path);
        if (!AssetDatabase.IsValidFolder(parent)) EnsureFolder(parent);
        AssetDatabase.CreateFolder(parent, name);
    }
}
