Shader "Hidden/Dissolver/Glitch"
{
    Properties
    {
        [HideInInspector] _VideoTex("Video", 2D) = "black" {}
    }

HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"
#include "Noise.hlsl"

TEXTURE2D(_VideoTex);
float2 _VideoCrop;
float2 _FrameFit; // Size of the video frame relative to the screen
float _Intensity;
float _Reveal;
uint _Seed;       // Changes every glitch frame
uint _RevealSeed; // Stays the same through one transition

float3 SampleVideo(float2 uv)
{
    uv = (uv - 0.5) / _FrameFit;
    float3 color = SAMPLE_TEXTURE2D_LOD(_VideoTex, sampler_LinearClamp, uv * _VideoCrop + 0.5, 0).rgb;
    return all(abs(uv) < 0.5) ? color : 0;
}

float3 SampleSource(float2 uv, bool video)
{
    uv = saturate(uv);
    return video ? SampleVideo(uv) : SAMPLE_TEXTURE2D_X_LOD(_BlitTexture, sampler_LinearClamp, uv, 0).rgb;
}

float4 Frag(Varyings input) : SV_Target
{
    float2 uv = input.texcoord;
    float2 grid = float2(16 * _ScreenParams.x / _ScreenParams.y, 16);

    // Blocks merge in runs of varying length, like damaged slices of a video stream.
    float2 cell = floor(uv * grid);
    float run = floor(Hash4(uint4(cell.y, _Seed, 0, 1)).x * 6) + 1;
    float2 slice = float2(floor(cell.x / run), cell.y);
    float4 h1 = Hash4(uint4(slice, _Seed, 2));
    float4 h2 = Hash4(uint4(slice, _Seed, 3));
    float4 row = Hash4(uint4(floor(uv.y * 90), _Seed, 0, 4));

    // The live video comes back slice by slice. Each slice flips once.
    float2 revealSlice = float2(floor(cell.x / 3), cell.y);
    bool video = Hash4(uint4(revealSlice, _RevealSeed, 5)).x < _Reveal;

    float2 offset = 0;
    if (h1.x < _Intensity * 0.55) offset += (h1.yz - 0.5) * float2(0.35, 0.12);
    if (row.x < _Intensity * 0.35) offset.x += (row.y - 0.5) * 0.12;
    offset *= _Intensity;

    // Lost blocks repeat one coarse row of pixels.
    float2 p = uv + offset;
    if (h2.x < _Intensity * 0.2) p.y = (cell.y + h2.y) / grid.y;

    float split = _Intensity * (0.006 + 0.03 * h2.z * h2.z);
    float3 color;
    color.r = SampleSource(p + float2(split, 0), video).r;
    color.g = SampleSource(p, video).g;
    color.b = SampleSource(p - float2(split, 0), video).b;

    // A few slices lose their luma or overshoot.
    if (h2.w < _Intensity * 0.08) color = color.gbr * 1.2;
    return float4(color, 1);
}

ENDHLSL

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "Glitch"
            Cull Off ZWrite Off ZTest Always
            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            ENDHLSL
        }
    }
}
