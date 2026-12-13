using UnityEngine;
#if ENABLE_INPUT_SYSTEM
using UnityEngine.InputSystem;
#endif

// ============================================================================
//  Shadertoy PBR + IBL 移植 · 驱动脚本
//
//  这个脚本只做三件事：
//    1. 每帧把 Shadertoy 的全局输入（iTime / iMouse / 屏幕坐标系方向）写给所有材质；
//    2. 在 Inspector 里提供「重置相机 / 重新计算 IBL」的小按钮；
//    3. 作为「本场景是否启用 Shadertoy PBR」的开关——
//       RendererFeature 检测到场景里没有它就不会渲染，避免影响其它场景。
//
//  注意：帧序号 iFrame 由 RendererFeature 内部维护（因为要和哪个 Pass 真正执行对齐），
//        这里只负责「新一次播放时让 Feature 把帧序号归零」。
// ============================================================================

[ExecuteAlways]
[DisallowMultipleComponent]
public class ShadertoyPBRDriver : MonoBehaviour
{
    private static ShadertoyPBRDriver s_Instance;

    /// <summary>
    /// 当前场景里的驱动脚本实例（RendererFeature 用它判断是否启用）。
    /// 项目关闭了 Enter Play Mode 的 Domain/Scene Reload，
    /// 退出再进入 Play 时 OnEnable 不一定会重新调用，所以这里做懒查找兜底。
    /// </summary>
    public static ShadertoyPBRDriver Instance
    {
        get
        {
            if (s_Instance == null)
                s_Instance = FindFirstObjectByType<ShadertoyPBRDriver>(FindObjectsInactive.Exclude);
            return s_Instance;
        }
    }

    /// <summary>每次 OnEnable 自增。RendererFeature 靠它判断要不要把 iFrame 归零。</summary>
    public static int SessionId { get; private set; }

    private static readonly int TimeId  = Shader.PropertyToID("_ShadertoyTime");
    private static readonly int MouseId = Shader.PropertyToID("_ShadertoyMouse");

    [Header("输入控制")]
    [Tooltip("按住鼠标左键拖动可以旋转相机（对应 Shadertoy 的 iMouse 行为）")]
    public bool enableMouseControl = true;

    [Tooltip("时间倍率（对应 Shadertoy 的 iTime；本 shader 只在 ANIMATE_LIGHTS 打开时才用到）")]
    public float timeScale = 1.0f;

    private Vector2 m_MousePosition;
    private float m_Time;

    private void Update()
    {
        if (s_Instance != this) s_Instance = this;

        m_Time += Time.deltaTime * timeScale;

        Shader.SetGlobalFloat(TimeId, m_Time);

        // Shadertoy 的 fragCoord 原点在左下角，而 SV_Position 在 D3D / Vulkan 上原点在左上角。
        // Image Pass 需要知道要不要把 Y 翻转过来。

        UpdateMouse();
    }

    private void UpdateMouse()
    {
        Vector2 mousePosition = m_MousePosition;
        bool pressed = false;

#if ENABLE_INPUT_SYSTEM
        UnityEngine.InputSystem.Mouse mouse = UnityEngine.InputSystem.Mouse.current;
        if (mouse != null)
        {
            mousePosition = mouse.position.ReadValue();
            pressed = enableMouseControl && mouse.leftButton.isPressed;
        }
#elif ENABLE_LEGACY_INPUT_MANAGER
        mousePosition = Input.mousePosition;
        pressed = enableMouseControl && Input.GetMouseButton(0);
#endif

        // Shadertoy 的 iMouse 约定：
        //   xy = 鼠标像素坐标（拖动时是当前位置，松开后保留最后一次位置）
        //   z  = 左键是否按下（>0 表示按下）
        if (pressed)
        {
            m_MousePosition = mousePosition;
        }

        Shader.SetGlobalVector(MouseId, new Vector4(m_MousePosition.x, m_MousePosition.y, pressed ? 1.0f : 0.0f, 0.0f));
    }

    [ContextMenu("重置相机与 IBL 缓存")]
    public void ResetCameraAndIBL()
    {
        // 让 RendererFeature 把 iFrame 归零：
        // 于是 Buffer A 会回到初始视角，Buffer B / C 会重新计算环境光数据。
        SessionId++;
        m_Time = 0.0f;
        m_MousePosition = Vector2.zero;
        Shader.SetGlobalVector(MouseId, Vector4.zero);
        Shader.SetGlobalFloat(TimeId, 0.0f);
    }
}
