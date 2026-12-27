using UnityEngine;

namespace Dissolver {

// Holds the state of the full-screen glitch. GlitchFeature looks for this component on the
// camera it renders and skips the pass while there is nothing to show.
[RequireComponent(typeof(Camera))]
public sealed class GlitchController : MonoBehaviour
{
    // Length of one glitch frame in seconds. At the display rate the pattern averages out
    // into noise, so it holds each one for about two frames.
    const float HoldTime = 1.0f / 30;

    [SerializeField, HideInInspector] Shader _shader = null;

    Material _material;
    uint _revealSeed;

    // Public members

    public float Intensity { get; set; }

    // Portion of the screen that already shows the live video
    public float Reveal { get; set; }

    public bool IsActive => _material != null && (Intensity > 0 || Reveal > 0);

    public void Restart() => _revealSeed++;

    public void SetVideo(Texture video, Vector2 crop, Vector2 fit)
    {
        if (_material == null) return;
        _material.SetTexture("_VideoTex", video != null ? video : Texture2D.blackTexture);
        _material.SetVector("_VideoCrop", crop);
        _material.SetVector("_FrameFit", fit);
    }

    internal Material UpdateMaterial()
    {
        _material.SetFloat("_Intensity", Intensity);
        _material.SetFloat("_Reveal", Reveal);
        _material.SetInteger("_Seed", (int)(Time.unscaledTimeAsDouble / HoldTime));
        _material.SetInteger("_RevealSeed", (int)_revealSeed);
        return _material;
    }

    // MonoBehaviour implementation

    void OnEnable() => _material = new Material(_shader);

    void OnDisable()
    {
        Destroy(_material);
        _material = null;
    }
}

} // namespace Dissolver
