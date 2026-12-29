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

// Pushes a frame pixel along its view ray to the given z. Whatever z is, the point stays
// on the same pixel for a camera at the capture position, which is what makes the switch
// from flat video to 3D invisible.
float3 FrameToWorld(float2 uv, float z)
{
    float2 ray = (uv * 2 - 1) * float2(FrameAspect, 1) * _CaptureTan;
    return float3(ray * (_CaptureDistance + z), z);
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

// Phase at which the surface under a frame UV comes loose. The mesh disappears and the
// ribbons take off by the same function, so one always replaces the other. It sweeps from
// the head down, and the noise breaks up the front line. The noise also leaves little to
// release at first, which made the breakup look late, so the power brings it forward.
float ReleasePhase(float2 uv)
{
    float2 p = (FrameToWorld(uv, 0).xy - _Subject.xy) / _Subject.w;
    float sweep = 0.5 - 0.6 * p.y;
    float noise = SimplexNoiseGrad(float3(p * 2.5, _Sweep.w)).w * 0.5 + 0.5;
    float order = saturate(lerp(sweep, noise, _Sweep.z));
    return lerp(_Sweep.x, _Sweep.y, pow(order, 1.5));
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
