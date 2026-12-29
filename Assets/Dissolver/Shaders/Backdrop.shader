Shader "Hidden/Dissolver/Backdrop"
{
HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Common.hlsl"
#include "Grid.hlsl"

TEXTURE2D(_FrameTex);
TEXTURE2D(_SurfaceTex);
TEXTURE2D(_BackdropTex);
float _BackdropLevel;
float _OrbitWeight;

void Vert(uint vertexID : SV_VertexID,
          out float4 outPosition : SV_Position,
          out float2 outTexCoord : TEXCOORD0)
{
    float2 uv = GridVertexToUV(vertexID);
    float z = SAMPLE_TEXTURE2D_LOD(_SurfaceTex, sampler_LinearClamp, uv, 0).z;
    outPosition = TransformWorldToHClip(FrameToWorld(uv, z));
    outTexCoord = uv;

    // The subject has to stay in front even where the estimated depths disagree. This
    // squeezes the backdrop into the far end of the depth range, where it still sorts
    // against itself.
#if UNITY_REVERSED_Z
    outPosition.z *= 0.01;
#else
    outPosition.z = lerp(outPosition.w, outPosition.z, 0.01);
#endif
}

float4 Frag(float4 position : SV_Position,
            float2 texCoord : TEXCOORD0) : SV_Target
{
    // The filled layer is low resolution, so it only shows where the subject was. The gap
    // includes a margin around the subject, which would appear as a halo at the capture
    // position. There the subject still hides its own image, so the gap can wait until
    // the camera has moved a little.
    float4 fill = SAMPLE_TEXTURE2D(_BackdropTex, sampler_LinearClamp, texCoord);
    float3 frame = SAMPLE_TEXTURE2D(_FrameTex, sampler_LinearClamp, texCoord).rgb;
    float gap = (1 - fill.a) * smoothstep(0, 0.04, _OrbitWeight);
    float3 color = lerp(frame, fill.rgb, gap);

    // Draining the color along with the light leaves all of it to the fragments.
    color = lerp(dot(color, float3(0.2126, 0.7152, 0.0722)), color, _BackdropLevel);
    return float4(color * _BackdropLevel, 1);
}

ENDHLSL

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "Backdrop"
            Cull Off
            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            ENDHLSL
        }
    }
}
