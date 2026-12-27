Shader "Hidden/Dissolver/Passthrough"
{
    Properties
    {
        [HideInInspector] _VideoTex("Video", 2D) = "black" {}
    }

HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Common.hlsl"

TEXTURE2D(_VideoTex);
float2 _VideoCrop;

void Vert(uint vertexID : SV_VertexID,
          out float4 outPosition : SV_Position,
          out float2 outTexCoord : TEXCOORD0)
{
    static const float2 corners[6] =
        { float2(0, 0), float2(0, 1), float2(1, 1), float2(0, 0), float2(1, 1), float2(1, 0) };
    float2 uv = corners[vertexID];
    outPosition = TransformWorldToHClip(FrameToWorld(uv, 0));
    outTexCoord = (uv - 0.5) * _VideoCrop + 0.5;
}

float4 Frag(float4 position : SV_Position,
            float2 texCoord : TEXCOORD0) : SV_Target
{
    return float4(SAMPLE_TEXTURE2D(_VideoTex, sampler_LinearClamp, texCoord).rgb, 1);
}

ENDHLSL

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "Passthrough"
            Cull Off ZWrite Off ZTest Always
            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            ENDHLSL
        }
    }
}
