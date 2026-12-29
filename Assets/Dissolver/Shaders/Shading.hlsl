#ifndef DISSOLVER_SHADING_INCLUDED
#define DISSOLVER_SHADING_INCLUDED

#include "Common.hlsl"

// Light on the fragments. Every style goes through these functions, which gives all of them
// the same shadows.

TEXTURE3D(_OcclusionTex);
TEXTURE2D_SHADOW(_ShadowTex);
SAMPLER_CMP(sampler_linear_clamp_compare);
float _Shadow;

// Axes of the shadow map. It looks along the key light.
static const float3 ShadowAxisX = normalize(cross(KeyLight, float3(0, 1, 0)));
static const float3 ShadowAxisY = cross(ShadowAxisX, KeyLight);

// Position in the shadow map with the depth in z, which grows away from the light. All of
// them run from 0 to 1 over the shaded box.
float3 WorldToShadow(float3 p)
{
    float3 h = _ShadeExtent / 2;
    p -= _ShadeOrigin + h;
    float3 q = float3(dot(p, ShadowAxisX), dot(p, ShadowAxisY), -dot(p, KeyLight));
    float3 r = float3(dot(h, abs(ShadowAxisX)), dot(h, abs(ShadowAxisY)), dot(h, abs(KeyLight)));
    q = q / r * 0.5 + 0.5;
#if UNITY_REVERSED_Z
    q.z = 1 - q.z;
#endif
    return q;
}

// Portion of the key light that reaches a point. The offsets are in world units, because
// the texels grow along with the box while the fragments stream away. They are just large
// enough to keep the fragments from shadowing themselves; larger ones would detach the
// shadows from fragments that nearly touch.
float SampleShadow(float3 p, float3 normal)
{
    normal *= dot(normal, KeyLight) < 0 ? -1 : 1;
    p += (KeyLight + normal) * _Subject.w * 0.004;

    float sum = 0;
    for (uint i = 0; i < 4; i++)
    {
        float2 offset = (float2(i & 1, i >> 1) - 0.5) * _Subject.w * 0.004;
        float3 q = WorldToShadow(p + ShadowAxisX * offset.x + ShadowAxisY * offset.y);
        sum += SAMPLE_TEXTURE2D_SHADOW(_ShadowTex, sampler_linear_clamp_compare, q);
    }
    return lerp(1, sum / 4, _Shadow);
}

// Vertex position for drawing the shadow map
float4 WorldToShadowClip(float3 p)
{
    float3 q = WorldToShadow(p);
    q.xy = q.xy * 2 - 1;
#if UNITY_UV_STARTS_AT_TOP
    q.y *= -1;
#endif
    return float4(q, 1);
}

// Portion of the ambient light that reaches a point. The shadow map separates each fragment
// from the ones behind it, and this volume darkens the inside of the tangle. The volume
// alone was tried as well, with rays toward the light, but its cells are wider than the gaps
// between the fragments.
float SampleAmbient(float3 p)
{
    float3 uvw = (p - _ShadeOrigin) / _ShadeExtent;
    return SAMPLE_TEXTURE3D_LOD(_OcclusionTex, sampler_LinearClamp, uvw, 0).x;
}

// The shape light plus a highlight, whose strength already includes the shadow
float3 ShadeFragment(float3 albedo, float3 normal, float ambient, float key, float sheen)
{
    return albedo * (ShapeLight(normal, ambient, key) * 1.25) + (albedo * 0.7 + 0.1) * sheen;
}

#endif
