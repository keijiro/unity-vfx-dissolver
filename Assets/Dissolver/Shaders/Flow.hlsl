#ifndef DISSOLVER_FLOW_INCLUDED
#define DISSOLVER_FLOW_INCLUDED

#include "Common.hlsl"

float3 _Wind;
float _Turbulence;
float _StepPhase;
float _StepLength;

// Swirl of the air around a fragment. Neighbors see almost the same field and flow together
// in locks. The slight shift by the random number is enough to fan them out.
float3 GetSwirl(float3 position, float3 random)
{
    float3 shift = (random - 0.5) * 0.2 - normalize(_Wind) * _StepPhase * 1.2;
    float3 q = (position - _Subject.xyz) / _Subject.w + shift;
    return CurlNoise(q * 0.8 + _Sweep.w) + CurlNoise(q * 1.9 - _Sweep.w) * 0.4;
}

#endif
