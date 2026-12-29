#ifndef DISSOLVER_COMMON_INCLUDED
#define DISSOLVER_COMMON_INCLUDED

#include "Noise.hlsl"

// RVM crops every input to this aspect ratio, so the whole effect works in it.
static const float FrameAspect = 16.0 / 9;

// The plane z = 0 passes through the subject, and the frame is two units high there.
// This converts a displacement on that plane into frame UV.
static const float2 WorldToFrame = 0.5 / float2(FrameAspect, 1);

float _CaptureTan;      // Tangent of half the vertical field of view of the capture
float _CaptureDistance; // Distance from the capture camera to the plane z = 0
float4 _Subject;        // Center (xyz) and size (w) of the subject
float4 _Sweep;          // First and last release phases (xy), noise amount (z), seed (w)
float _Phase;           // Position in the effect, from 0 to 1
int _Style;             // One of the styles below
float _PieceSize;       // Size of the largest piece in world units, unused by the ribbons
float3 _FragmentLife;   // Shortest and longest life (xy), phase that ends every life (z)

// Box that the shadow map and the occlusion volume cover
float3 _ShadeOrigin;
float3 _ShadeExtent;

// Keep in sync with DissolveStyle.
#define STYLE_RIBBONS 0
#define STYLE_FLOCK 1
#define STYLE_BLOCKS 2
#define STYLE_RODS 3
#define STYLE_SLICES 4

// Pushes a frame pixel along its view ray to the given z. Whatever z is, the point stays
// on the same pixel for a camera at the capture position, which is what makes the switch
// from flat video to 3D invisible.
float3 FrameToWorld(float2 uv, float z)
{
    float2 ray = (uv * 2 - 1) * float2(FrameAspect, 1) * _CaptureTan;
    return float3(ray * (_CaptureDistance + z), z);
}

// Frame UV of a point on the plane z = 0
float2 PlaneToFrame(float2 p)
{
    return p * WorldToFrame + 0.5;
}

// Outward normal of a shell of the subject. The surface map has the front z in x and the
// back z in y.
float3 SurfaceNormal(Texture2D<float4> map, SamplerState smp, float2 uv, bool back)
{
    float2 d = float2(1.0 / 256, 1.0 / 144);
    float4 l = map.SampleLevel(smp, uv - float2(d.x, 0), 0);
    float4 r = map.SampleLevel(smp, uv + float2(d.x, 0), 0);
    float4 b = map.SampleLevel(smp, uv - float2(0, d.y), 0);
    float4 t = map.SampleLevel(smp, uv + float2(0, d.y), 0);
    float3 dx = FrameToWorld(uv + float2(d.x, 0), back ? r.y : r.x) -
                FrameToWorld(uv - float2(d.x, 0), back ? l.y : l.x);
    float3 dy = FrameToWorld(uv + float2(0, d.y), back ? t.y : t.x) -
                FrameToWorld(uv - float2(0, d.y), back ? b.y : b.x);
    return normalize(cross(dy, dx)) * (back ? -1 : 1);
}

// Lattices that cut the subject into pieces. They lie on the plane z = 0 around the center
// of the subject and extend along the view rays, so a cell covers the same pixels at any
// depth.

// Corners of a kite, which is twice as tall as it is wide
static const float2 KiteSize = float2(0.5, 1);

float2 GetKiteCenter(float2 p)
{
    p /= KiteSize * _PieceSize;
    float2 q = floor(float2(p.x + p.y, p.y - p.x)) + 0.5;
    return float2(q.x - q.y, q.x + q.y) / 2 * KiteSize * _PieceSize;
}

float2 GetBlockCenter(float2 p)
{
    return (floor(p / _PieceSize) + 0.5) * _PieceSize;
}

// Center (xy) and size (z) of the cell in a quadtree with three levels
float3 GetRodCell(float2 p)
{
    float size = _PieceSize;
    for (uint level = 0; level < 2; level++)
    {
        uint2 cell = (int2)floor(p / size) + 32768;
        if (Hash4(uint4(cell, asuint(_Sweep.w), 16 + level)).x < 0.35) break;
        size /= 2;
    }
    return float3((floor(p / size) + 0.5) * size, size);
}

// Center (x) and height (y) of a slice. Some of them are cut in half once more.
float2 GetSliceCell(float y)
{
    float size = _PieceSize;
    uint cell = (int)floor(y / size) + 32768;
    if (Hash4(uint4(cell, 0, asuint(_Sweep.w), 18)).x < 0.5) size /= 2;
    return float2((floor(y / size) + 0.5) * size, size);
}

// Phase at which the surface under a frame UV comes loose. The mesh disappears and the
// fragments take off by the same function, so one always replaces the other. It sweeps from
// the head down, and the noise breaks up the front line. The noise also leaves little to
// release at first, which made the breakup look late, so the power brings it forward.
//
// A piece takes everything in its cell with it, so the whole cell uses the phase of its
// center.
float ReleasePhase(float2 uv)
{
    float2 p = FrameToWorld(uv, 0).xy - _Subject.xy;
    if (_Style == STYLE_FLOCK) p = GetKiteCenter(p);
    if (_Style == STYLE_BLOCKS) p = GetBlockCenter(p);
    if (_Style == STYLE_RODS) p = GetRodCell(p).xy;
    if (_Style == STYLE_SLICES) p = float2(0, GetSliceCell(p.y).x);
    p /= _Subject.w;
    float sweep = 0.5 - 0.6 * p.y;
    float noise = SimplexNoiseGrad(float3(p * 2.5, _Sweep.w)).w * 0.5 + 0.5;
    float order = saturate(lerp(sweep, noise, _Sweep.z));
    return lerp(_Sweep.x, _Sweep.y, pow(order, 1.5));
}

// Size of a fragment relative to the original, which drops to nothing at the end of its
// life. Shrinking instead of fading keeps the fragments opaque, which needs no sorting.
float GetRemainingSize(float release, float random)
{
    float life = lerp(_FragmentLife.x, _FragmentLife.y, random);
    life = clamp(_FragmentLife.z - release, 1e-3, life);
    return 1 - smoothstep(life * 0.5, life, _Phase - release);
}

// The key light comes from the capture side, so the camera sees it raking across the
// subject after the orbit.
static const float3 KeyLight = normalize(float3(-0.35, 0.65, -0.7));

// The video already contains its own lighting. This multiplier is about one on a surface
// that faces the capture camera, and only adds the shape that the orbit has to reveal.
// The arguments after the normal are the portions of the ambient light and the key light
// that get through.
float ShapeLight(float3 normal, float ambient, float key)
{
    float wrap = dot(normal, KeyLight) * 0.5 + 0.5;
    return 0.35 * ambient + 1.0 * key * wrap * wrap;
}

#endif
