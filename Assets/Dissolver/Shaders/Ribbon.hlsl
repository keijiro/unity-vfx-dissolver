#ifndef DISSOLVER_RIBBON_INCLUDED
#define DISSOLVER_RIBBON_INCLUDED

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

#endif
