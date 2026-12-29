using UnityEngine;

namespace Dissolver {

public sealed partial class DissolveEffect
{
    // Timing

    [field:Header("Timing")]

    [field:SerializeField, Range(60, 200)]
    public float Bpm { get; set; } = 120;

    // Length of the whole effect in quarter notes
    [field:SerializeField, Range(1, 4)]
    public int Beats { get; set; } = 2;

    // Reconstruction

    [field:Header("Reconstruction")]

    // Exaggeration of the estimated depth
    [field:SerializeField, Range(0, 2)]
    public float Relief { get; set; } = 1;

    // Depth of the inflated body relative to its width
    [field:SerializeField, Range(0, 1.5f)]
    public float Roundness { get; set; } = 0.75f;

    // Camera

    [field:Header("Camera")]

    [field:SerializeField, Range(0, 90)]
    public float OrbitAngle { get; set; } = 70;

    [field:SerializeField, Range(-30, 30)]
    public float OrbitPitch { get; set; } = 8;

    // Extra angles in the middle of the orbit: how far it dips below the final pitch, and
    // how far it leans to the side. The chase leans the other way.
    [field:SerializeField, Range(0, 30)]
    public float OrbitDip { get; set; } = 16;

    [field:SerializeField, Range(-30, 30)]
    public float OrbitBank { get; set; } = 12;

    // Portion of the distance to the subject that the opening move covers
    [field:SerializeField, Range(0, 0.5f)]
    public float PushIn { get; set; } = 0.25f;

    // How far the camera follows the ribbons, relative to the size of the subject, and
    // how far it turns after them
    [field:SerializeField, Range(0, 3)]
    public float ChaseDistance { get; set; } = 1.2f;

    [field:SerializeField, Range(0, 60)]
    public float ChaseTurn { get; set; } = 22;

    // Ribbons. The lengths are relative to the size of the subject, so that a full figure
    // and a close-up break into the same number of pieces.

    [field:Header("Ribbons")]

    [field:SerializeField, Range(0, 1.5f)]
    public float RibbonLength { get; set; } = 0.6f;

    [field:SerializeField, Range(0, 0.05f)]
    public float RibbonWidth { get; set; } = 0.02f;

    // Distance the wind covers over the full length of the effect
    [field:SerializeField]
    public Vector3 Wind { get; set; } = new Vector3(0, 0.3f, 5);

    [field:SerializeField, Range(0, 10)]
    public float Turbulence { get; set; } = 2.2f;

    // Shadows that the ribbons cast on each other
    [field:SerializeField, Range(0, 1)]
    public float Shadow { get; set; } = 1;

    // Loss of ambient light inside the tangle. One follows from the area of the ribbons.
    [field:SerializeField, Range(0, 2)]
    public float Occlusion { get; set; } = 1;

    // References

    [SerializeField, HideInInspector] ComputeShader _reconstruction = null;
    [SerializeField, HideInInspector] ComputeShader _ribbons = null;
    [SerializeField, HideInInspector] ComputeShader _occlusion = null;
    [SerializeField, HideInInspector] Shader _passthroughShader = null;
    [SerializeField, HideInInspector] Shader _backdropShader = null;
    [SerializeField, HideInInspector] Shader _bodyShader = null;
    [SerializeField, HideInInspector] Shader _ribbonShader = null;

    [Space]
    [SerializeField] Camera _camera = null;
}

} // namespace Dissolver
