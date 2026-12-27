#ifndef DISSOLVER_NOISE_INCLUDED
#define DISSOLVER_NOISE_INCLUDED

// PCG hash (Jarzynski and Olano, 2020)
uint4 Pcg4d(uint4 v)
{
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z;
    v ^= v >> 16;
    v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z;
    return v;
}

float4 Hash4(uint4 v)
{
    return (Pcg4d(v) >> 8) / 16777216.0;
}

float3 LatticeGradient(float3 p)
{
    float3 g = Hash4(uint4((int3)p + 32768, 0)).xyz * 2 - 1;
    return g / max(length(g), 1e-3);
}

// 3D simplex noise: the gradient in xyz and the value in w
float4 SimplexNoiseGrad(float3 v)
{
    float3 i = floor(v + dot(v, 1.0 / 3));
    float3 x0 = v - i + dot(i, 1.0 / 6);

    float3 g = step(x0.yzx, x0.xyz);
    float3 l = 1 - g;
    float3 i1 = min(g.xyz, l.zxy);
    float3 i2 = max(g.xyz, l.zxy);

    float3 x1 = x0 - i1 + 1.0 / 6;
    float3 x2 = x0 - i2 + 1.0 / 3;
    float3 x3 = x0 - 0.5;

    float3 g0 = LatticeGradient(i);
    float3 g1 = LatticeGradient(i + i1);
    float3 g2 = LatticeGradient(i + i2);
    float3 g3 = LatticeGradient(i + 1);

    float4 m = max(0.5 - float4(dot(x0, x0), dot(x1, x1), dot(x2, x2), dot(x3, x3)), 0);
    float4 m3 = m * m * m;
    float4 m4 = m3 * m;
    float4 px = float4(dot(g0, x0), dot(g1, x1), dot(g2, x2), dot(g3, x3));
    float4 k = -8 * m3 * px;

    float3 grad = k.x * x0 + k.y * x1 + k.z * x2 + k.w * x3 +
                  m4.x * g0 + m4.y * g1 + m4.z * g2 + m4.w * g3;
    return 105 * float4(grad, dot(m4, px));
}

// The cross product of two gradient fields is divergence-free, which takes two noise
// evaluations instead of the six that finite differences of a vector potential need.
// The scale brings the typical magnitude close to one.
float3 CurlNoise(float3 p)
{
    float3 a = SimplexNoiseGrad(p).xyz;
    float3 b = SimplexNoiseGrad(p.yzx + float3(31.4, -47.2, 17.9)).xyz;
    return cross(a, b) * 0.25;
}

#endif
