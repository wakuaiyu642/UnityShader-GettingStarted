using System.Collections.Generic;
using System.IO;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using UnityEngine.SceneManagement;

// ============================================================================
//  PBR Learning · 一键搭建最简 PBR 场景
//
//  菜单：Tools/PBR 学习/创建最简 PBR 场景
//
//  只做四件事：
//    1. 生成材质：3x3 的金属度 x 光滑度矩阵 + 1 个贴图球 + 1 块地板
//    2. 新建场景：地板 + 9 个球 + 1 个贴图球 + 平行光 + 相机 + 后处理 Volume
//    3. 天空盒使用 Unity 默认天空盒（提供环境光/反射）
//    4. 相机使用项目里已有的「干净 Renderer」（index 1），避免受旧后处理 Feature 影响
// ============================================================================

public static class PBRSimpleSetup
{
    private const string Root        = "Assets/UnityShader/PBRLearning";
    private const string ShaderPath  = Root + "/Shaders/PBR_Simple.shader";
    private const string MaterialDir = Root + "/Materials";
    private const string SceneDir    = Root + "/Scene";
    private const string SettingsDir = Root + "/Settings";

    private const string ScenePath   = SceneDir + "/Scene_PBR_Simple.unity";
    private const string ProfilePath = SettingsDir + "/PBRSimpleVolume.asset";

    private const string DogKnightAlbedo = "Assets/DogKnight/Texture/Albedo.png";
    private const string DogKnightNormal = "Assets/DogKnight/Texture/Normal.png";
    private const string GroundAlbedo    = "Assets/UnityShader/10AdvancedTexture/Texture/Wall/white_stucco_diff_4k.jpg";

    // 3x3 矩阵：行 = 金属度，列 = 光滑度
    private static readonly float[] kMetallicValues   = { 0.0f, 0.5f, 1.0f };
    private static readonly float[] kSmoothnessValues = { 0.05f, 0.5f, 0.95f };

    // 每个球的反照率颜色（金属球时这个颜色就是 F0 反射色）
    private static readonly Color[,] kBaseColors =
    {
        // 金属度 0：彩色塑料
        { new Color(0.85f, 0.30f, 0.20f), new Color(0.25f, 0.60f, 0.30f), new Color(0.25f, 0.45f, 0.90f) },
        // 金属度 0.5：中间值
        { new Color(0.80f, 0.75f, 0.65f), new Color(0.65f, 0.65f, 0.70f), new Color(0.90f, 0.55f, 0.35f) },
        // 金属度 1：金/银/铜
        { new Color(1.00f, 0.78f, 0.34f), new Color(0.97f, 0.96f, 0.92f), new Color(0.95f, 0.64f, 0.54f) },
    };

    [MenuItem("Tools/PBR 学习/创建最简 PBR 场景", priority = 1)]
    public static void CreateScene()
    {
        AssetDatabase.Refresh();
        EnsureFolder(Root);
        EnsureFolder(Root + "/Shaders");
        EnsureFolder(MaterialDir);
        EnsureFolder(SceneDir);
        EnsureFolder(SettingsDir);

        Shader shader = AssetDatabase.LoadAssetAtPath<Shader>(ShaderPath);
        if (shader == null)
        {
            Debug.LogError($"[PBR] 找不到 Shader：{ShaderPath}（等编译完成后再执行一次）");
            return;
        }

        // 法线贴图必须是 NormalMap 导入类型，否则 UnpackNormal 会错误
        FixNormalMapImport(DogKnightNormal);

        Texture2D dogAlbedo   = AssetDatabase.LoadAssetAtPath<Texture2D>(DogKnightAlbedo);
        Texture2D dogNormal   = AssetDatabase.LoadAssetAtPath<Texture2D>(DogKnightNormal);
        Texture2D groundTex   = AssetDatabase.LoadAssetAtPath<Texture2D>(GroundAlbedo);

        if (dogAlbedo == null || dogNormal == null)
        {
            Debug.LogWarning("[PBR] DogKnight 贴图找不到，贴图球将只显示白色反照率。");
        }

        // ---------------- 1. 材质 ----------------
        Material[,] sphereMaterials = new Material[3, 3];

        for (int row = 0; row < 3; row++)
        {
            for (int col = 0; col < 3; col++)
            {
                string matName = $"M_PBR_M{kMetallicValues[row]:F1}_S{kSmoothnessValues[col]:F2}";
                Material mat = GetOrCreateMaterial(MaterialDir + "/" + matName + ".mat", shader);

                mat.SetColor("_BaseColor", kBaseColors[row, col]);
                mat.SetFloat("_Metallic", kMetallicValues[row]);
                mat.SetFloat("_Smoothness", kSmoothnessValues[col]);
                mat.SetFloat("_NormalScale", 1.0f);
                mat.SetFloat("_AmbientStrength", 1.0f);
                mat.SetFloat("_EnvReflectionStrength", 1.0f);
                mat.SetTexture("_BaseMap", null);
                mat.SetTextureScale("_BaseMap", Vector2.one);
                mat.DisableKeyword("_NORMALMAP");
                mat.SetFloat("_UseNormalMap", 0.0f);

                EditorUtility.SetDirty(mat);
                sphereMaterials[row, col] = mat;
            }
        }

        // 贴图球：Albedo + Normal
        Material texturedMat = GetOrCreateMaterial(MaterialDir + "/M_PBR_Textured.mat", shader);
        texturedMat.SetTexture("_BaseMap", dogAlbedo);
        texturedMat.SetTextureScale("_BaseMap", Vector2.one);
        texturedMat.SetColor("_BaseColor", Color.white);
        texturedMat.SetFloat("_Metallic", 0.2f);
        texturedMat.SetFloat("_Smoothness", 0.55f);
        texturedMat.SetTexture("_NormalMap", dogNormal);
        texturedMat.SetFloat("_NormalScale", 1.0f);
        texturedMat.SetFloat("_UseNormalMap", 1.0f);
        texturedMat.EnableKeyword("_NORMALMAP");
        EditorUtility.SetDirty(texturedMat);

        // 地板材质
        Material groundMat = GetOrCreateMaterial(MaterialDir + "/M_PBR_Ground.mat", shader);
        groundMat.SetTexture("_BaseMap", groundTex);
        groundMat.SetTextureScale("_BaseMap", new Vector2(400.0f, 400.0f));  // 平铺（地面极大，避免看到边缘）
        groundMat.SetColor("_BaseColor", new Color(0.55f, 0.55f, 0.55f));
        groundMat.SetFloat("_Metallic", 0.0f);
        groundMat.SetFloat("_Smoothness", 0.35f);
        groundMat.SetFloat("_NormalScale", 1.0f);
        groundMat.SetFloat("_UseNormalMap", 0.0f);
        groundMat.DisableKeyword("_NORMALMAP");
        EditorUtility.SetDirty(groundMat);

        // ---------------- 2. 后处理 Volume（ACES 色调映射 + 一点点 Bloom） ----------------
        VolumeProfile profile = GetOrCreateVolumeProfile();

        // ---------------- 3. 新建场景 ----------------
        if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo())
            return;

        Scene scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);

        // 天空盒 + 环境光（默认天空盒会同时作为 IBL 的漫反射和高光来源）
        RenderSettings.skybox = AssetDatabase.GetBuiltinExtraResource<Material>("Default-Skybox.mat");
        RenderSettings.ambientMode = AmbientMode.Skybox;
        RenderSettings.ambientIntensity = 1.2f;
        RenderSettings.defaultReflectionMode = DefaultReflectionMode.Skybox;
        DynamicGI.UpdateEnvironment();

        GameObject root = new GameObject("PBR Simple Scene");

        // 地板
        GameObject ground = GameObject.CreatePrimitive(PrimitiveType.Plane);
        ground.name = "Ground";
        ground.transform.SetParent(root.transform);
        ground.transform.position = new Vector3(0.0f, 0.0f, -0.5f);
        ground.transform.localScale = new Vector3(200.0f, 1.0f, 200.0f);
        ground.GetComponent<Renderer>().sharedMaterial = groundMat;
        Object.DestroyImmediate(ground.GetComponent<Collider>());

        // 3x3 球体矩阵
        for (int row = 0; row < 3; row++)
        {
            for (int col = 0; col < 3; col++)
            {
                GameObject sphere = GameObject.CreatePrimitive(PrimitiveType.Sphere);
                sphere.name = $"Sphere_M{kMetallicValues[row]:F1}_S{kSmoothnessValues[col]:F2}";
                sphere.transform.SetParent(root.transform);
                sphere.transform.position = new Vector3(
                    (col - 1) * 2.8f,
                    0.75f,
                    (row - 1) * 2.8f - 0.8f);
                sphere.transform.localScale = Vector3.one * 1.5f;
                sphere.GetComponent<Renderer>().sharedMaterial = sphereMaterials[row, col];
                Object.DestroyImmediate(sphere.GetComponent<Collider>());
            }
        }

        // 贴图球（演示 Albedo + Normal Map）
        GameObject texturedSphere = GameObject.CreatePrimitive(PrimitiveType.Sphere);
        texturedSphere.name = "Sphere_Textured";
        texturedSphere.transform.SetParent(root.transform);
        texturedSphere.transform.position = new Vector3(4.5f, 0.85f, -0.5f);
        texturedSphere.transform.localScale = Vector3.one * 1.7f;
        texturedSphere.GetComponent<Renderer>().sharedMaterial = texturedMat;
        Object.DestroyImmediate(texturedSphere.GetComponent<Collider>());

        // 平行光（主光）
        GameObject lightObject = new GameObject("Directional Light");
        lightObject.transform.SetParent(root.transform);
        lightObject.transform.rotation = Quaternion.Euler(48.0f, -32.0f, 0.0f);
        Light mainLight = lightObject.AddComponent<Light>();
        mainLight.type = LightType.Directional;
        mainLight.color = new Color(1.0f, 0.96f, 0.90f);
        mainLight.intensity = 2.2f;
        mainLight.shadows = LightShadows.Soft;
        mainLight.shadowStrength = 0.9f;

        // 相机
        GameObject cameraObject = new GameObject("Main Camera");
        cameraObject.transform.SetParent(root.transform);
        cameraObject.tag = "MainCamera";
        cameraObject.transform.position = new Vector3(0.0f, 2.8f, -9.5f);
        cameraObject.transform.LookAt(new Vector3(0.0f, 0.7f, 0.5f));

        Camera camera = cameraObject.AddComponent<Camera>();
        camera.clearFlags = CameraClearFlags.Skybox;
        camera.fieldOfView = 40.0f;
        camera.nearClipPlane = 0.1f;
        camera.farClipPlane = 100.0f;

        UniversalAdditionalCameraData cameraData = camera.GetUniversalAdditionalCameraData();
        cameraData.renderPostProcessing = true;
        cameraData.SetRenderer(GetCleanRendererIndex());
        EditorUtility.SetDirty(cameraData);

        // 全局 Volume
        GameObject volumeObject = new GameObject("Global Volume");
        volumeObject.transform.SetParent(root.transform);
        Volume volume = volumeObject.AddComponent<Volume>();
        volume.isGlobal = true;
        volume.priority = 0.0f;
        volume.sharedProfile = profile;

        EditorSceneManager.MarkSceneDirty(scene);
        EditorSceneManager.SaveScene(scene, ScenePath);

        // 把 Scene 视图对准球体，打开场景就能看到
        SceneView sceneView = SceneView.lastActiveSceneView;
        if (sceneView != null)
        {
            sceneView.pivot = new Vector3(0.0f, 0.9f, -0.5f);
            sceneView.size = 7.0f;
            sceneView.rotation = Quaternion.Euler(18.0f, 0.0f, 0.0f);
            sceneView.Repaint();
        }

        AssetDatabase.SaveAssets();
        AssetDatabase.Refresh();

        Debug.Log(
            "[PBR] 最简 PBR 场景已创建！\n" +
            $"场景：{ScenePath}\n" +
            "直接按 Play（或在 Scene 视图里看）即可。\n" +
            "3x3 球：行 = 金属度 0 / 0.5 / 1，列 = 光滑度 0.05 / 0.5 / 0.95；右边大球用了 DogKnight 的 Albedo + Normal 贴图。");
    }

    // ========================================================================
    //  工具函数
    // ========================================================================

    private static Material GetOrCreateMaterial(string path, Shader shader)
    {
        Material material = AssetDatabase.LoadAssetAtPath<Material>(path);
        if (material == null)
        {
            material = new Material(shader);
            AssetDatabase.CreateAsset(material, path);
        }
        else
        {
            material.shader = shader;
        }
        return material;
    }

    private static VolumeProfile GetOrCreateVolumeProfile()
    {
        VolumeProfile profile = AssetDatabase.LoadAssetAtPath<VolumeProfile>(ProfilePath);
        if (profile == null)
        {
            profile = ScriptableObject.CreateInstance<VolumeProfile>();
            AssetDatabase.CreateAsset(profile, ProfilePath);
        }

        // ACES 色调映射
        Tonemapping tonemapping = null;
        foreach (VolumeComponent component in profile.components)
        {
            tonemapping = component as Tonemapping;
            if (tonemapping != null) break;
        }

        if (tonemapping == null)
        {
            tonemapping = profile.Add<Tonemapping>();
            AssetDatabase.AddObjectToAsset(tonemapping, profile);
        }
        tonemapping.mode.Override(TonemappingMode.ACES);

        // Bloom（让金属高光/天空更通透）
        Bloom bloom = null;
        foreach (VolumeComponent component in profile.components)
        {
            bloom = component as Bloom;
            if (bloom != null) break;
        }

        if (bloom == null)
        {
            bloom = profile.Add<Bloom>();
            AssetDatabase.AddObjectToAsset(bloom, profile);
        }
        bloom.threshold.Override(1.05f);
        bloom.intensity.Override(0.35f);
        bloom.scatter.Override(0.60f);

        EditorUtility.SetDirty(profile);
        AssetDatabase.SaveAssets();
        return profile;
    }

    private static void FixNormalMapImport(string path)
    {
        TextureImporter importer = AssetImporter.GetAtPath(path) as TextureImporter;
        if (importer != null && importer.textureType != TextureImporterType.NormalMap)
        {
            importer.textureType = TextureImporterType.NormalMap;
            importer.SaveAndReimport();
        }
    }

    /// <summary>取一个「干净的」Renderer 索引：优先用项目里非默认的专用 Renderer（index 1）。</summary>
    private static int GetCleanRendererIndex()
    {
        UniversalRenderPipelineAsset pipeline = GraphicsSettings.currentRenderPipeline as UniversalRenderPipelineAsset;
        if (pipeline == null)
            return 0;

        SerializedObject serializedPipeline = new SerializedObject(pipeline);
        SerializedProperty rendererList = serializedPipeline.FindProperty("m_RendererDataList");
        int count = rendererList != null ? rendererList.arraySize : 1;

        return count > 1 ? 1 : 0;
    }

    private static void EnsureFolder(string assetPath)
    {
        if (AssetDatabase.IsValidFolder(assetPath))
            return;

        string[] parts = assetPath.Split('/');
        string current = parts[0];

        for (int i = 1; i < parts.Length; i++)
        {
            string next = current + "/" + parts[i];
            if (!AssetDatabase.IsValidFolder(next))
                AssetDatabase.CreateFolder(current, parts[i]);
            current = next;
        }
    }
}
