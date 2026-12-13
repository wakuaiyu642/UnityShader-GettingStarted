using System.Collections.Generic;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;

// ============================================================================
//  Shadertoy PBR + IBL 移植 · 一键搭建工具（编辑器菜单）
//
//  菜单：Tools/Shadertoy/创建 PBR 场景与资源
//
//  它会自动完成：
//    1. 生成 4 个材质（对应 4 个 Pass）
//    2. 生成环境 Cubemap / 细节纹理的「占位资源」（之后可替换成原版贴图）
//    3. 创建专用的 UniversalRendererData（不污染项目现有的 Adam Renderer）
//    4. 把专用 Renderer 追加到当前 URP 管线的 Renderer 列表里
//    5. 新建场景 Scene_Shadertoy_PBR.unity：
//         - Main Camera（Renderer Index 指向第 4 步创建的专用 Renderer）
//         - Shadertoy PBR Driver（驱动脚本）
// ============================================================================

public static class ShadertoyPBRSetup
{
    private const string Root         = "Assets/UnityShader/Shadertoy";
    private const string ShaderDir    = Root + "/Shaders";
    private const string MaterialDir  = Root + "/Settings/Materials";
    private const string SettingsDir  = Root + "/Settings";
    private const string TextureDir   = Root + "/Textures";
    private const string SceneDir     = Root + "/Scene";

    private const string ScenePath    = SceneDir + "/Scene_Shadertoy_PBR.unity";
    private const string RendererPath = SettingsDir + "/ShadertoyRenderer.asset";

    // 注意：Unity 的「单张 equirect 经纬图 -> Cubemap」是导入器功能，
    // 所以这里保持 .png 扩展名，由 TextureImporter 把它导入成 Cubemap 类型。
    private const string EnvCubePath  = TextureDir + "/EnvCube_Placeholder.png";
    private const string DetailPath   = TextureDir + "/Detail_Placeholder.png";

    // 正式贴图的约定路径：把文件放到这里，再执行「创建 PBR 场景与资源」就会自动使用
    private const string EnvUffiziPath       = TextureDir + "/Env_Uffizi.png";
    private const string DetailGreyNoisePath = TextureDir + "/Detail_GreyNoise.png";

    // ========================================================================
    //  菜单入口
    // ========================================================================

    [MenuItem("Tools/Shadertoy/创建 PBR 场景与资源", priority = 1)]
    public static void CreateSceneAndAssets()
    {
        AssetDatabase.Refresh();

        if (!EnsureFolders())
            return;

        // ---------- 1. 材质 ----------
        Material matA = GetOrCreateMaterial("BufferA_Camera", ShaderDir + "/BufferA_Camera.shader");
        Material matB = GetOrCreateMaterial("BufferB_DiffuseIBL", ShaderDir + "/BufferB_DiffuseIBL.shader");
        Material matC = GetOrCreateMaterial("BufferC_SpecularIBL", ShaderDir + "/BufferC_SpecularIBL.shader");
        Material matImage = GetOrCreateMaterial("Image_PBR", ShaderDir + "/Image_PBR.shader");

        if (matA == null || matB == null || matC == null || matImage == null)
        {
            Debug.LogError("[Shadertoy PBR] 材质创建失败，请确认 Shaders 目录里的 4 个 .shader 已经编译通过。");
            return;
        }

        // ---------- 2. 输入贴图：有正式贴图就用正式的，否则用占位贴图 ----------
        Cubemap envCube;
        if (File.Exists(AssetPathToAbsolute(EnvUffiziPath)))
            envCube = ImportEnvironmentCubemapAsset(EnvUffiziPath);
        else
            envCube = GetOrCreateEnvironmentCubemap();

        Texture2D detailTex;
        if (File.Exists(AssetPathToAbsolute(DetailGreyNoisePath)))
            detailTex = ImportDetailTextureAsset(DetailGreyNoisePath);
        else
            detailTex = GetOrCreateDetailTexture();

        // ---------- 3. 专用 Renderer + RendererFeature ----------
        UniversalRendererData rendererData = GetOrCreateRendererData(matA, matB, matC, matImage, envCube, detailTex);
        if (rendererData == null)
            return;

        // ---------- 4. 把 Renderer 追加到当前 URP 管线 ----------
        int rendererIndex = EnsureRendererInPipeline(rendererData);
        if (rendererIndex < 0)
            return;

        // ---------- 5. 新建场景 ----------
        CreateScene(rendererIndex);

        AssetDatabase.SaveAssets();
        AssetDatabase.Refresh();

        Debug.Log(
            "[Shadertoy PBR] 搭建完成！\n" +
            $"场景：{ScenePath}\n" +
            $"Renderer：{RendererPath}（已追加到当前 URP 管线的第 {rendererIndex} 个 Renderer）\n" +
            "按 Play 即可看到效果。\n" +
            "提示：Textures 里目前是占位贴图，拿到原版环境 Cubemap / 细节纹理后，" +
            "在 ShadertoyRenderer 的 Feature 设置里替换即可。");
    }

    [MenuItem("Tools/Shadertoy/把选中的贴图设为环境 Cubemap", priority = 20)]
    public static void ImportSelectedEnvironmentCubemap()
    {
        Texture2D selected = Selection.activeObject as Texture2D;
        if (selected == null)
        {
            Debug.LogWarning("[Shadertoy PBR] 请先在 Project 窗口里选中一张 equirect（经纬）环境图。");
            return;
        }

        string path = AssetDatabase.GetAssetPath(selected);
        Cubemap cubemap = ImportEnvironmentCubemapAsset(path);
        if (cubemap == null)
            return;

        AssignToFeature(feature => feature.settings.environmentCubemap = cubemap);
        Debug.Log($"[Shadertoy PBR] 环境 Cubemap 已设置为：{path}");
    }

    [MenuItem("Tools/Shadertoy/把选中的贴图设为细节纹理", priority = 21)]
    public static void ImportSelectedDetailTexture()
    {
        Texture2D selected = Selection.activeObject as Texture2D;
        if (selected == null)
        {
            Debug.LogWarning("[Shadertoy PBR] 请先在 Project 窗口里选中作为 iChannel3 的细节贴图。");
            return;
        }

        string path = AssetDatabase.GetAssetPath(selected);
        Texture2D texture = ImportDetailTextureAsset(path);
        if (texture == null)
            return;

        AssignToFeature(feature => feature.settings.detailTexture = texture);
        Debug.Log($"[Shadertoy PBR] 细节纹理已设置为：{path}");
    }

    /// <summary>按「环境 Cubemap」的正确设置导入一张 equirect 经纬图。</summary>
    private static Cubemap ImportEnvironmentCubemapAsset(string path)
    {
        TextureImporter importer = AssetImporter.GetAtPath(path) as TextureImporter;
        if (importer == null)
        {
            Debug.LogWarning($"[Shadertoy PBR] 不是可导入的贴图文件：{path}");
            return null;
        }

        // 环境 Cubemap 的正确导入设置：
        //   - sRGB 关闭：原版 shader 在 getRadiance() 里手动做 inv_gamma
        //   - Cube + Latitude-Longitude：由单张经纬图生成 Cubemap
        //   - Clamp：避免 u=0/1 接缝
        importer.textureShape    = TextureImporterShape.TextureCube;
        importer.generateCubemap = TextureImporterGenerateCubemap.Cylindrical;
        importer.sRGBTexture     = false;
        importer.filterMode      = FilterMode.Bilinear;
        importer.wrapMode        = TextureWrapMode.Clamp;
        importer.mipmapEnabled   = false;
        importer.SaveAndReimport();

        Cubemap cubemap = AssetDatabase.LoadAssetAtPath<Cubemap>(path);
        if (cubemap == null)
            Debug.LogError($"[Shadertoy PBR] 导入成 Cubemap 失败：{path}");

        return cubemap;
    }

    /// <summary>按「细节纹理」的正确设置导入一张 2D 贴图。</summary>
    private static Texture2D ImportDetailTextureAsset(string path)
    {
        TextureImporter importer = AssetImporter.GetAtPath(path) as TextureImporter;
        if (importer == null)
        {
            Debug.LogWarning($"[Shadertoy PBR] 不是可导入的贴图文件：{path}");
            return null;
        }

        // 细节纹理当数据图使用：关闭 sRGB、Repeat（三平面映射会平铺）、保留 mipmap
        importer.textureShape       = TextureImporterShape.Texture2D;
        importer.sRGBTexture        = false;
        importer.wrapMode           = TextureWrapMode.Repeat;
        importer.filterMode         = FilterMode.Bilinear;
        importer.mipmapEnabled      = true;
        importer.textureCompression = TextureImporterCompression.Uncompressed;
        importer.SaveAndReimport();

        Texture2D texture = AssetDatabase.LoadAssetAtPath<Texture2D>(path);
        if (texture == null)
            Debug.LogError($"[Shadertoy PBR] 导入细节纹理失败：{path}");

        return texture;
    }

    /// <summary>把 Assets/... 路径转成磁盘绝对路径。</summary>
    private static string AssetPathToAbsolute(string assetPath)
    {
        string projectRoot = Directory.GetParent(Application.dataPath).FullName;
        return Path.Combine(projectRoot, assetPath);
    }

    /// <summary>在专用 Renderer 里找到我们的 Feature 并修改它的设置。</summary>
    private static void AssignToFeature(System.Action<ShadertoyPBRRendererFeature> assign)
    {
        ShadertoyPBRRendererFeature feature = AssetDatabase
            .LoadAllAssetsAtPath(RendererPath)
            .OfType<ShadertoyPBRRendererFeature>()
            .FirstOrDefault();

        if (feature == null)
        {
            Debug.LogError("[Shadertoy PBR] 找不到 Renderer Feature，请先执行「创建 PBR 场景与资源」。");
            return;
        }

        assign(feature);
        EditorUtility.SetDirty(feature);
        AssetDatabase.SaveAssets();
        AssetDatabase.Refresh();
    }

    [MenuItem("Tools/Shadertoy/打开 PBR 场景", priority = 2)]
    public static void OpenScene()
    {
        if (!File.Exists(ScenePath))
        {
            Debug.LogWarning("[Shadertoy PBR] 场景还不存在，请先执行「创建 PBR 场景与资源」。");
            return;
        }

        if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo())
            return;

        EditorSceneManager.OpenScene(ScenePath, OpenSceneMode.Single);
    }

    // ========================================================================
    //  文件夹 / 材质
    // ========================================================================

    private static bool EnsureFolders()
    {
        EnsureFolder(Root);
        EnsureFolder(ShaderDir);
        EnsureFolder(MaterialDir);
        EnsureFolder(SettingsDir);
        EnsureFolder(TextureDir);
        EnsureFolder(SceneDir);
        return true;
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

    private static Material GetOrCreateMaterial(string materialName, string shaderPath)
    {
        Shader shader = AssetDatabase.LoadAssetAtPath<Shader>(shaderPath);
        if (shader == null)
        {
            Debug.LogError($"[Shadertoy PBR] 找不到 Shader：{shaderPath}");
            return null;
        }

        string path = MaterialDir + "/" + materialName + ".mat";
        Material material = AssetDatabase.LoadAssetAtPath<Material>(path);

        if (material == null)
        {
            material = new Material(shader) { name = materialName };
            AssetDatabase.CreateAsset(material, path);
        }
        else
        {
            material.shader = shader;
            EditorUtility.SetDirty(material);
        }

        return material;
    }

    // ========================================================================
    //  专用 Renderer（复制一份 PC_Renderer 作为模板，再清空 / 写入我们的 Feature）
    // ========================================================================

    private static UniversalRendererData GetOrCreateRendererData(
        Material matA, Material matB, Material matC, Material matImage,
        Cubemap envCube, Texture2D detailTex)
    {
        UniversalRendererData rendererData = AssetDatabase.LoadAssetAtPath<UniversalRendererData>(RendererPath);

        if (rendererData == null)
        {
            // 用项目里现成的 PC_Renderer 作为模板复制，
            // 这样 shader 资源、后处理资源等默认引用都是齐全的。
            const string templatePath = "Assets/Settings/PC_Renderer.asset";
            if (!AssetDatabase.CopyAsset(templatePath, RendererPath))
            {
                Debug.LogError($"[Shadertoy PBR] 复制模板 Renderer 失败：{templatePath}");
                return null;
            }

            rendererData = AssetDatabase.LoadAssetAtPath<UniversalRendererData>(RendererPath);
        }

        if (rendererData == null)
        {
            Debug.LogError("[Shadertoy PBR] 创建 Renderer 失败。");
            return null;
        }

        // 找到（或创建）我们自己的 Feature 子资源
        ShadertoyPBRRendererFeature feature = AssetDatabase
            .LoadAllAssetsAtPath(RendererPath)
            .OfType<ShadertoyPBRRendererFeature>()
            .FirstOrDefault();

        if (feature == null)
        {
            feature = ScriptableObject.CreateInstance<ShadertoyPBRRendererFeature>();
            feature.name = "Shadertoy PBR Renderer Feature";
            AssetDatabase.AddObjectToAsset(feature, rendererData);
        }

        // 更新 Feature 的参数
        feature.settings.bufferACameraMaterial        = matA;
        feature.settings.bufferBDiffuseIBLMaterial    = matB;
        feature.settings.bufferCSpecularIBLMaterial   = matC;
        feature.settings.imagePBRMaterial             = matImage;

        // 不为空就覆盖：这样把正式贴图放进 Textures 后重跑一次菜单即可生效
        if (envCube != null)
            feature.settings.environmentCubemap = envCube;

        if (detailTex != null)
            feature.settings.detailTexture = detailTex;

        EditorUtility.SetDirty(feature);

        // 清空 Renderer 的 Feature 列表，只保留我们自己的（这个 Renderer 是专用的）
        var serializedRenderer = new SerializedObject(rendererData);
        SerializedProperty featuresProperty = serializedRenderer.FindProperty("m_RendererFeatures");
        SerializedProperty featureMapProperty = serializedRenderer.FindProperty("m_RendererFeatureMap");

        featuresProperty.arraySize = 1;
        featuresProperty.GetArrayElementAtIndex(0).objectReferenceValue = feature;

        featureMapProperty.arraySize = 1;
        if (AssetDatabase.TryGetGUIDAndLocalFileIdentifier(feature, out _, out long localFileId))
            featureMapProperty.GetArrayElementAtIndex(0).longValue = localFileId;

        serializedRenderer.ApplyModifiedPropertiesWithoutUndo();
        rendererData.SetDirty();

        AssetDatabase.SaveAssets();
        return rendererData;
    }

    // ========================================================================
    //  把专用 Renderer 追加到当前 URP 管线的 Renderer 列表
    // ========================================================================

    private static int EnsureRendererInPipeline(UniversalRendererData rendererData)
    {
        UniversalRenderPipelineAsset pipeline = GraphicsSettings.currentRenderPipeline as UniversalRenderPipelineAsset;

        if (pipeline == null)
        {
            Debug.LogError("[Shadertoy PBR] 当前项目的渲染管线不是 URP，请先在 Project Settings > Graphics 里指定 URP 管线。");
            return -1;
        }

        var serializedPipeline = new SerializedObject(pipeline);
        SerializedProperty rendererList = serializedPipeline.FindProperty("m_RendererDataList");

        // 已经追加过就直接返回索引
        for (int i = 0; i < rendererList.arraySize; i++)
        {
            if (rendererList.GetArrayElementAtIndex(i).objectReferenceValue == rendererData)
                return i;
        }

        int newIndex = rendererList.arraySize;
        rendererList.arraySize = newIndex + 1;
        rendererList.GetArrayElementAtIndex(newIndex).objectReferenceValue = rendererData;

        serializedPipeline.ApplyModifiedPropertiesWithoutUndo();
        EditorUtility.SetDirty(pipeline);
        AssetDatabase.SaveAssets();

        return newIndex;
    }

    // ========================================================================
    //  新建场景
    // ========================================================================

    private static void CreateScene(int rendererIndex)
    {
        if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo())
            return;

        UnityEngine.SceneManagement.Scene scene =
            EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);

        // ---------- 根节点，方便整理 ----------
        GameObject root = new GameObject("Shadertoy PBR");

        // ---------- Main Camera ----------
        GameObject cameraObject = new GameObject("Main Camera");
        cameraObject.transform.SetParent(root.transform);
        // 相机位置对最终画面没有影响（shader 自己算相机），
        // 这里放一个合理的位置只是方便在 Scene 视图里观察。
        cameraObject.transform.position = new Vector3(0.0f, 0.0f, -20.0f);
        cameraObject.tag = "MainCamera";

        Camera camera = cameraObject.AddComponent<Camera>();
        camera.clearFlags = CameraClearFlags.SolidColor;
        camera.backgroundColor = Color.black;
        camera.fieldOfView = 60.0f;
        camera.nearClipPlane = 0.01f;
        camera.farClipPlane = 1000.0f;

        UniversalAdditionalCameraData cameraData = camera.GetUniversalAdditionalCameraData();
        cameraData.renderPostProcessing = false;
        cameraData.SetRenderer(rendererIndex);   // 指向我们的专用 Renderer
        EditorUtility.SetDirty(cameraData);

        // ---------- Driver ----------
        GameObject driverObject = new GameObject("Shadertoy PBR Driver");
        driverObject.transform.SetParent(root.transform);
        driverObject.AddComponent<ShadertoyPBRDriver>();

        EditorSceneManager.MarkSceneDirty(scene);
        EditorSceneManager.SaveScene(scene, ScenePath);

        Debug.Log($"[Shadertoy PBR] 新场景已创建：{ScenePath}");
    }

    // ========================================================================
    //  占位贴图生成（之后替换成原版贴图即可）
    // ========================================================================

    private static Cubemap GetOrCreateEnvironmentCubemap()
    {
        // 清理旧版本生成失败的 .cubemap（那是把 PNG 改名导致的坏资产）
        string legacyBrokenPath = TextureDir + "/EnvCube_Placeholder.cubemap";
        if (File.Exists(Path.Combine(Directory.GetParent(Application.dataPath).FullName, legacyBrokenPath)))
        {
            AssetDatabase.DeleteAsset(legacyBrokenPath);
        }

        Cubemap existing = AssetDatabase.LoadAssetAtPath<Cubemap>(EnvCubePath);
        if (existing != null)
            return existing;

        // 先生成一张 equirect（经纬）图，再让 Unity 的纹理导入器把它变成 Cubemap
        GenerateEquirectTexture(EnvCubePath, 512, 256);

        AssetDatabase.Refresh();

        TextureImporter importer = AssetImporter.GetAtPath(EnvCubePath) as TextureImporter;
        if (importer != null)
        {
            importer.textureShape       = TextureImporterShape.TextureCube;
            importer.generateCubemap    = TextureImporterGenerateCubemap.Cylindrical; // Latitude-Longitude
            importer.sRGBTexture        = false;   // Shadertoy 原版在 shader 里手动做 inv_gamma
            importer.filterMode         = FilterMode.Bilinear;
            importer.wrapMode           = TextureWrapMode.Clamp;
            importer.mipmapEnabled      = false;
            importer.SaveAndReimport();
        }

        return AssetDatabase.LoadAssetAtPath<Cubemap>(EnvCubePath);
    }

    private static Texture2D GetOrCreateDetailTexture()
    {
        Texture2D existing = AssetDatabase.LoadAssetAtPath<Texture2D>(DetailPath);
        if (existing != null)
            return existing;

        GenerateDetailTexture(DetailPath, 256);
        AssetDatabase.Refresh();

        TextureImporter importer = AssetImporter.GetAtPath(DetailPath) as TextureImporter;
        if (importer != null)
        {
            importer.sRGBTexture     = false;   // 当数据图使用
            importer.wrapMode        = TextureWrapMode.Repeat;
            importer.filterMode      = FilterMode.Bilinear;
            importer.mipmapEnabled   = true;
            importer.textureCompression = TextureImporterCompression.Uncompressed;
            importer.SaveAndReimport();
        }

        return AssetDatabase.LoadAssetAtPath<Texture2D>(DetailPath);
    }

    /// <summary>生成一张简单的 equirect 环境图（渐变天空 + 太阳），仅用于占位。</summary>
    private static void GenerateEquirectTexture(string assetPath, int width, int height)
    {
        var texture = new Texture2D(width, height, TextureFormat.RGBA32, false);
        Vector3 sunDir = new Vector3(0.3f, 0.8f, 0.5f).normalized;

        for (int y = 0; y < height; y++)
        {
            // v = 0 在底部（南极），1 在顶部（北极）
            float v = (y + 0.5f) / height;
            float phi = (v - 0.5f) * Mathf.PI;          // -PI/2 .. PI/2（纬度）
            float cosPhi = Mathf.Cos(phi);
            float sinPhi = Mathf.Sin(phi);

            for (int x = 0; x < width; x++)
            {
                float u = (x + 0.5f) / width;
                float theta = (u - 0.5f) * 2.0f * Mathf.PI;  // -PI .. PI（经度）

                Vector3 dir = new Vector3(cosPhi * Mathf.Cos(theta), sinPhi, cosPhi * Mathf.Sin(theta));

                // 天空 / 地面渐变
                float up = Mathf.Clamp01(dir.y * 0.5f + 0.5f);
                Color ground = new Color(0.30f, 0.28f, 0.26f);
                Color sky    = new Color(0.55f, 0.72f, 0.95f);
                Color color  = Color.Lerp(ground, sky, Mathf.SmoothStep(0.0f, 1.0f, up));

                // 太阳
                float sun = Mathf.Max(0.0f, Vector3.Dot(dir, sunDir));
                color += new Color(1.0f, 0.95f, 0.85f) * Mathf.Pow(sun, 64.0f) * 3.0f;

                texture.SetPixel(x, y, color);
            }
        }

        texture.Apply();
        WriteTextureToAssetPath(assetPath, texture.EncodeToPNG());
        Object.DestroyImmediate(texture);
    }

    /// <summary>生成一张「噪声斑点」细节纹理，仅用于占位。</summary>
    private static void GenerateDetailTexture(string assetPath, int size)
    {
        var texture = new Texture2D(size, size, TextureFormat.RGBA32, false);
        var random = new System.Random(20261204);

        // 生成几层随机值网格，双线性插值后叠加，得到平滑的斑点噪声。
        // 网格越密频率越高，权重决定各层的贡献。
        const int octaveCount = 3;
        int[] grids = { 10, 22, 46 };
        float[] weights = { 0.5f, 0.3f, 0.2f };
        float[][,] noise = new float[octaveCount][,];

        for (int o = 0; o < octaveCount; o++)
        {
            int g = grids[o];
            noise[o] = new float[g + 1, g + 1];
            for (int y = 0; y <= g; y++)
                for (int x = 0; x <= g; x++)
                    noise[o][x, y] = (float)random.NextDouble();
        }

        for (int y = 0; y < size; y++)
        {
            for (int x = 0; x < size; x++)
            {
                float value = 0.0f;

                for (int o = 0; o < octaveCount; o++)
                {
                    int g = grids[o];
                    float fx = (float)x / size * g;
                    float fy = (float)y / size * g;

                    int x0 = Mathf.FloorToInt(fx);
                    int y0 = Mathf.FloorToInt(fy);
                    int x1 = (x0 + 1) % g;
                    int y1 = (y0 + 1) % g;

                    x0 %= g;
                    y0 %= g;

                    float tx = fx - Mathf.Floor(fx);
                    float ty = fy - Mathf.Floor(fy);
                    tx = Mathf.SmoothStep(0.0f, 1.0f, tx);
                    ty = Mathf.SmoothStep(0.0f, 1.0f, ty);

                    float a = Mathf.Lerp(noise[o][x0, y0], noise[o][x1, y0], tx);
                    float b = Mathf.Lerp(noise[o][x0, y1], noise[o][x1, y1], tx);
                    value += Mathf.Lerp(a, b, ty) * weights[o];
                }

                // 映射成柔和的灰色斑点（对比度不要太高，否则法线扰动会很夸张）
                float c = Mathf.Lerp(0.15f, 0.95f,
                    Mathf.SmoothStep(0.0f, 1.0f, Mathf.InverseLerp(0.30f, 0.70f, value)));
                texture.SetPixel(x, y, new Color(c, c, c, 1.0f));
            }
        }

        texture.Apply();
        WriteTextureToAssetPath(assetPath, texture.EncodeToPNG());
        Object.DestroyImmediate(texture);
    }

    private static void WriteTextureToAssetPath(string assetPath, byte[] pngBytes)
    {
        string projectRoot = Directory.GetParent(Application.dataPath).FullName;
        string absolutePath = Path.Combine(projectRoot, assetPath);
        string directory = Path.GetDirectoryName(absolutePath);

        if (!Directory.Exists(directory))
            Directory.CreateDirectory(directory);

        File.WriteAllBytes(absolutePath, pngBytes);
    }
}
