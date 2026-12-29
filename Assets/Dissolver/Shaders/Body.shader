Shader "Hidden/Dissolver/Body"
{
HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Common.hlsl"
#include "Grid.hlsl"

TEXTURE2D(_FrameTex);
Texture2D<float4> _SurfaceTex;
float _OrbitWeight;

// Instance 0 is the front shell and instance 1 the back shell.
void Vert(uint vertexID : SV_VertexID,
          uint instanceID : SV_InstanceID,
          out float4 outPosition : SV_Position,
          out float2 outTexCoord : TEXCOORD0,
          out nointerpolation float outBack : TEXCOORD1)
{
    float2 uv = GridVertexToUV(vertexID);
    float4 surface = SAMPLE_TEXTURE2D_LOD(_SurfaceTex, sampler_LinearClamp, uv, 0);
    outPosition = TransformWorldToHClip(FrameToWorld(uv, instanceID ? surface.y : surface.x));
    outTexCoord = uv;
    outBack = instanceID;
}

float4 Frag(float4 position : SV_Position,
            float2 texCoord : TEXCOORD0,
            nointerpolation float back : TEXCOORD1) : SV_Target
{
    float4 frame = SAMPLE_TEXTURE2D(_FrameTex, sampler_LinearClamp, texCoord);

    // Sharpened to the width of one pixel for alpha-to-coverage
    float alpha = saturate((frame.a - 0.5) / max(fwidth(frame.a), 1e-3) + 0.5);
    clip(min(alpha - 0.01, ReleasePhase(texCoord) - _Phase));

    float3 normal = SurfaceNormal(_SurfaceTex, sampler_LinearClamp, texCoord, back > 0.5);
    float light = ShapeLight(normal, 1, 1);

    // Repeating the picture on the back shell would show a second face beside the first
    // one in a close-up. A coarse mip level leaves only its rough colors.
    if (back > 0.5)
    {
        frame.rgb = SAMPLE_TEXTURE2D_LOD(_FrameTex, sampler_TrilinearClamp, texCoord, 5).rgb;
        light *= 0.6;
    }
    return float4(frame.rgb * lerp(1, light, _OrbitWeight), alpha);
}

ENDHLSL

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "Body"
            Cull Off
            AlphaToMask On
            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            ENDHLSL
        }
    }
}
