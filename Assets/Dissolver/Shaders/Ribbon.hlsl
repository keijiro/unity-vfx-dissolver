#ifndef DISSOLVER_RIBBON_INCLUDED
#define DISSOLVER_RIBBON_INCLUDED

#include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Macros.hlsl"
#include "Common.hlsl"

// Keep in sync with DissolveEffect.RibbonNodeCount.
#define RIBBON_NODE_COUNT 48

// Keep the size in sync with DissolveEffect.RibbonNodeStride.
struct RibbonNode
{
    float3 position;
    float width;    // Half width
    float3 side;    // Direction across the ribbon at the origin of the node
    float release;  // Phase at which the node comes loose
    float2 uv;      // Frame UV at the origin of the node
    float2 sideUV;  // Frame UV displacement per unit of width
};

float3 _RibbonLife; // Shortest and longest life (xy), phase that ends every life (z)

// Box that the shadow map and the occlusion volume cover
float3 _ShadeOrigin;
float3 _ShadeExtent;

// The simulation only provides the large curves. These functions add the rest of the
// shape. They are here because the occlusion has to come from the ribbons as drawn.

float4 GetRibbonRandom(uint ribbon)
{
    return Hash4(uint4(ribbon, asuint(_Sweep.w), 0, 5));
}

float GetNodeAge(RibbonNode node)
{
    return max(_Phase - node.release, 0);
}

// Node position with a wave that travels down the ribbon like on a flag
float3 GetNodePosition(RibbonNode node, int index, float4 random)
{
    float age = GetNodeAge(node);
    float along = index / (RIBBON_NODE_COUNT - 1.0);
    float wave = sin(along * 9 - age * 22 + random.w * 2 * PI);
    float amplitude = _Subject.w * 0.035 * smoothstep(0, 0.25, age) * along;
    return node.position + float3(0.3, 0.9, -0.3) * wave * amplitude;
}

// Half width: petal outline, then a taper to nothing at the end of its life. Shrinking
// instead of fading keeps the ribbons opaque, which needs no sorting. The release is that
// of the first node, because a ribbon ages as a whole.
//
// A ribbon that hasn't come loose yet has its full width here. It lies on the surface of
// the body, so everything that computes shadows can use it in place of the body.
float GetNodeWidth(RibbonNode node, int index, float release, float4 random)
{
    float outline = pow(saturate(sin(index / (RIBBON_NODE_COUNT - 1.0) * PI)), 0.7);
    float life = lerp(_RibbonLife.x, _RibbonLife.y, random.y);
    life = clamp(_RibbonLife.z - release, 1e-3, life);
    return node.width * outline * (1 - smoothstep(life * 0.5, life, _Phase - release));
}

#endif
