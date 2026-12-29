Shader "Hidden/Dissolver/Piece"
{
HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Piece.hlsl"
#include "Shading.hlsl"

TEXTURE2D(_FrameTex);
Texture2D<float4> _SurfaceTex;
StructuredBuffer<uint> _PieceCounter;
StructuredBuffer<Piece> _Pieces;
uint _PieceColumns;

// The box of a piece is a row of columns with four vertices each. Only the slices have more
// than two columns, to follow the outline of the body.
float3 GetCorner(uint vertexID)
{
    static const float2 kite[4] = { float2(0, 1), float2(1, 0), float2(0, -1), float2(-1, 0) };
    uint3 index = uint3(vertexID / 4, vertexID & 1, (vertexID >> 1) & 1);
    float3 box = index / float3(_PieceColumns - 1, 1, 1) * 2 - 1;
    return _Style == STYLE_FLOCK ? float3(kite[vertexID & 3], 0) : box;
}

void Vert(uint vertexID : SV_VertexID,
          uint instanceID : SV_InstanceID,
          out float4 outPosition : SV_Position,
          out float2 outTexCoord : TEXCOORD0,
          out float3 outWorldPos : TEXCOORD1,
          out float3 outLocal : TEXCOORD2,
          out nointerpolation float4 outCore : TEXCOORD3,
          out nointerpolation float3 outAxisX : TEXCOORD4,
          out nointerpolation float3 outAxisY : TEXCOORD5)
{
    Piece piece = _Pieces[instanceID];
    float3 corner = GetCorner(vertexID);

    outWorldPos = GetPiecePoint(piece, corner, _SurfaceTex, sampler_LinearClamp);
    outPosition = TransformWorldToHClip(outWorldPos);

    // The buffer keeps old pieces beyond the counter. A piece also has to wait for its
    // release, when it takes over from the mesh.
    if (instanceID >= _PieceCounter[0] || _Phase < piece.release) outPosition = 0;

    outTexCoord = PlaneToFrame(piece.origin.xy + corner.xy * piece.extent.xy);
    outLocal = corner;

    float3x3 tumble = GetTumble(piece);
    outAxisX = tumble._m00_m10_m20;
    outAxisY = tumble._m01_m11_m21;
    outCore = float4(piece.core, piece.layer, smoothstep(0, 0.12, _Phase - piece.release));
}

// A slice is too wide for a single color. This looks for a safe one nearby in the direction
// where the matte rises.
float2 GetSliceCore(float2 uv)
{
    for (uint i = 0; i < 4; i++)
    {
        float2 d = float2(0.006, 0);
        float l = SAMPLE_TEXTURE2D_LOD(_FrameTex, sampler_LinearClamp, uv - d, 3).a;
        float r = SAMPLE_TEXTURE2D_LOD(_FrameTex, sampler_LinearClamp, uv + d, 3).a;
        if (min(l, r) < 0.95) uv += r > l ? d : -d;
    }
    return uv;
}

float4 Frag(float4 position : SV_Position,
            float2 texCoord : TEXCOORD0,
            float3 worldPos : TEXCOORD1,
            float3 local : TEXCOORD2,
            nointerpolation float4 core : TEXCOORD3,
            nointerpolation float3 axisX : TEXCOORD4,
            nointerpolation float3 axisY : TEXCOORD5) : SV_Target
{
    float3 view = normalize(_WorldSpaceCameraPos - worldPos);
    float3 normal = normalize(cross(ddx(worldPos), ddy(worldPos)));
    normal *= dot(normal, view) < 0 ? -1 : 1;

    float key = SampleShadow(worldPos, normal);
    float ambient = SampleAmbient(worldPos);

    // Repeating the picture on every layer would show a row of faces. Coarse mip levels leave
    // only its rough colors inside of the body. The matte in the same sample tells how much
    // of the scene behind got mixed in, and the piece falls back to a safe color there.
    float layer = _Style == STYLE_FLOCK || _Style == STYLE_BLOCKS ? core.z : local.z * 0.5 + 0.5;
    float bias = 4 * smoothstep(0, 0.3, layer);
    float4 rough = SAMPLE_TEXTURE2D_BIAS(_FrameTex, sampler_TrilinearClamp, texCoord, bias);
    if (_Style == STYLE_SLICES) core.xy = GetSliceCore(texCoord);
    float3 safe = SAMPLE_TEXTURE2D_LOD(_FrameTex, sampler_TrilinearClamp, core.xy, 2).rgb;
    float3 albedo = lerp(safe, rough.rgb, smoothstep(0.7, 0.98, rough.a));

    // Bending the normal at the edges makes them look rounded, and they catch the light.
    if (_Style != STYLE_FLOCK)
    {
        float3 bend = pow(abs(local), 10) * sign(local);
        normal = normalize(normal + (axisX * bend.x + axisY * bend.y +
                                     cross(axisX, axisY) * bend.z) * 0.6);
    }

    float3 halfway = normalize(KeyLight + view);
    float sheen = pow(saturate(dot(normal, halfway)), 24) * key;
    float3 shaded = ShadeFragment(albedo, normal, ambient, key, sheen);
    return float4(lerp(albedo, shaded, core.w), 1);
}

void VertShadow(uint vertexID : SV_VertexID,
                uint instanceID : SV_InstanceID,
                out float4 outPosition : SV_Position)
{
    float3 p = GetPiecePoint(_Pieces[instanceID], GetCorner(vertexID),
                             _SurfaceTex, sampler_LinearClamp);
    outPosition = instanceID < _PieceCounter[0] ? WorldToShadowClip(p) : 0;
}

void FragShadow() {}

ENDHLSL

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "Piece"
            Cull Off
            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            ENDHLSL
        }

        // DissolveEffect draws this pass by itself. The tag keeps URP away from it.
        Pass
        {
            Name "Shadow"
            Tags { "LightMode" = "DissolverShadow" }
            Cull Off
            ColorMask 0
            HLSLPROGRAM
            #pragma vertex VertShadow
            #pragma fragment FragShadow
            ENDHLSL
        }
    }
}
