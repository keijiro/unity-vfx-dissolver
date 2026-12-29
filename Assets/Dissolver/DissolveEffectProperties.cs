using UnityEngine;

namespace Dissolver {

public sealed partial class DissolveEffect
{
    // How the body comes apart. A change takes effect with the next trigger.
    [field:SerializeField]
    public DissolveStyle Style { get; set; } = DissolveStyle.Ribbons;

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

    // How far the camera follows the fragments, relative to the size of the subject, and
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

    // Pieces of the other styles. The sizes are relative to the size of the subject, too. The
    // lower limits keep a close-up within the capacity of the piece buffer.

    [field:Header("Pieces")]

    // Height of a sheet of paper, which is half as wide
    [field:SerializeField, Range(0.035f, 0.2f)]
    public float KiteSize { get; set; } = 0.04f;

    // Edge of the largest blocks. The smallest ones are a quarter of it.
    [field:SerializeField, Range(0.08f, 0.3f)]
    public float BlockSize { get; set; } = 0.12f;

    // Width of the thickest rods. The thinnest ones are a quarter of it.
    [field:SerializeField, Range(0.04f, 0.3f)]
    public float RodSize { get; set; } = 0.08f;

    // Height of the thickest slices. The thinnest ones are half of it.
    [field:SerializeField, Range(0.02f, 0.2f)]
    public float SliceSize { get; set; } = 0.03f;

    // Air and shading, for all styles

    [field:Header("Air")]

    // Distance the wind covers over the full length of the effect
    [field:SerializeField]
    public Vector3 Wind { get; set; } = new Vector3(0, 0.3f, 5);

    [field:SerializeField, Range(0, 10)]
    public float Turbulence { get; set; } = 2.2f;

    [field:Header("Shading")]

    // Shadows that the fragments cast on each other
    [field:SerializeField, Range(0, 1)]
    public float Shadow { get; set; } = 1;

    // Loss of ambient light inside the tangle. One follows from the area of the fragments.
    [field:SerializeField, Range(0, 2)]
    public float Occlusion { get; set; } = 1;

    // References

    [SerializeField, HideInInspector] ComputeShader _reconstruction = null;
    [SerializeField, HideInInspector] ComputeShader _ribbons = null;
    [SerializeField, HideInInspector] ComputeShader _pieces = null;
    [SerializeField, HideInInspector] ComputeShader _occlusion = null;
    [SerializeField, HideInInspector] Shader _passthroughShader = null;
    [SerializeField, HideInInspector] Shader _backdropShader = null;
    [SerializeField, HideInInspector] Shader _bodyShader = null;
    [SerializeField, HideInInspector] Shader _ribbonShader = null;
    [SerializeField, HideInInspector] Shader _pieceShader = null;

    [Space]
    [SerializeField] Camera _camera = null;
}

} // namespace Dissolver
