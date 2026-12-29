Shader "Hidden/Dissolver/Ribbon"
{
HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Ribbon.hlsl"

TEXTURE2D(_FrameTex);
TEXTURE3D(_OcclusionTex);
TEXTURE2D_SHADOW(_ShadowTex);
SAMPLER_CMP(sampler_linear_clamp_compare);
StructuredBuffer<RibbonNode> _RibbonNodes;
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
// the texels grow along with the box while the ribbons stream away. They are just large
// enough to keep the ribbons from shadowing themselves; larger ones would detach the
// shadows from ribbons that nearly touch.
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

// Center and directions of a ribbon at a node
void GetNodeFrame(uint ribbon, int index, out float3 center, out float3 tangent, out float3 binormal)
{
    uint first = ribbon * RIBBON_NODE_COUNT;
    int prevIndex = max(index - 1, 0);
    int nextIndex = min(index + 1, RIBBON_NODE_COUNT - 1);
    RibbonNode node = _RibbonNodes[first + index];
    float4 h = GetRibbonRandom(ribbon);

    center = GetNodePosition(node, index, h);
    float3 prev = GetNodePosition(_RibbonNodes[first + prevIndex], prevIndex, h);
    float3 next = GetNodePosition(_RibbonNodes[first + nextIndex], nextIndex, h);

    // The ribbon starts flat on the surface. The side vector is then roughly horizontal,
    // and the camera ends up looking along it, so a quarter turn presents the flat of the
    // ribbon to the camera. The rest is a loose curl along its length.
    float age = GetNodeAge(node);
    float along = index / (RIBBON_NODE_COUNT - 1.0);
    float curl = sin(along * 5 + h.x * 2 * PI + age * 9) * 0.8 + (h.z - 0.5);
    float twist = smoothstep(0, 0.2, age) * (PI / 2 + curl);
    tangent = SafeNormalize(next - prev);
    binormal = SafeNormalize(node.side - tangent * dot(node.side, tangent));
    binormal = binormal * cos(twist) + cross(tangent, binormal) * sin(twist);
}

void Vert(uint vertexID : SV_VertexID,
          uint instanceID : SV_InstanceID,
          out float4 outPosition : SV_Position,
          out float2 outTexCoord : TEXCOORD0,
          out float3 outWorldPos : TEXCOORD1,
          out float3 outNormal : NORMAL,
          out float3 outTangent : TANGENT,
          out float2 outProfile : TEXCOORD2)
{
    int index = vertexID / 2;
    float edge = (vertexID & 1) ? 1 : -1;
    uint first = instanceID * RIBBON_NODE_COUNT;
    RibbonNode node = _RibbonNodes[first + index];

    float3 center, tangent, binormal;
    GetNodeFrame(instanceID, index, center, tangent, binormal);

    // A ribbon only becomes visible at its release, when it takes over from the mesh
    // under it.
    float release = _RibbonNodes[first].release;
    float width = GetNodeWidth(node, index, release, GetRibbonRandom(instanceID));
    width *= smoothstep(0, 0.02, _Phase - release);

    outWorldPos = center + binormal * edge * width;
    outPosition = TransformWorldToHClip(outWorldPos);
    outTexCoord = node.uv + node.sideUV * edge * width;
    outNormal = cross(binormal, tangent);
    outTangent = tangent;
    outProfile = float2(edge, smoothstep(0, 0.12, GetNodeAge(node)));
}

float4 Frag(float4 position : SV_Position,
            float2 texCoord : TEXCOORD0,
            float3 worldPos : TEXCOORD1,
            float3 normal : NORMAL,
            float3 tangent : TANGENT,
            float2 profile : TEXCOORD2) : SV_Target
{
    float3 view = normalize(_WorldSpaceCameraPos - worldPos);
    tangent = normalize(tangent);
    normal = normalize(normal);
    normal *= dot(normal, view) < 0 ? -1 : 1;

    // The shadow map separates each ribbon from the ones behind it, and the volume darkens
    // the inside of the tangle. The volume alone was tried as well, with rays toward the
    // light, but its cells are wider than the gaps between the ribbons.
    float key = SampleShadow(worldPos, normal);
    float3 uvw = (worldPos - _ShadeOrigin) / _ShadeExtent;
    float ambient = SAMPLE_TEXTURE3D_LOD(_OcclusionTex, sampler_LinearClamp, uvw, 0).x;

    // Bending the normal across the width makes the flat strip look like a curled petal.
    normal = normalize(normal + cross(tangent, normal) * profile.x * 0.6);

    // Silk: the shape light plus an anisotropic highlight along the threads
    float3 albedo = SAMPLE_TEXTURE2D(_FrameTex, sampler_LinearClamp, texCoord).rgb;
    float3 halfway = normalize(KeyLight + view);
    float th = dot(tangent, halfway);
    float sheen = pow(saturate(1 - th * th), 24) * saturate(dot(normal, halfway)) * key;
    float3 silk = albedo * (ShapeLight(normal, ambient, key) * 1.25) + (albedo * 0.7 + 0.1) * sheen;
    return float4(lerp(albedo, silk, profile.y), 1);
}

void VertShadow(uint vertexID : SV_VertexID,
                uint instanceID : SV_InstanceID,
                out float4 outPosition : SV_Position)
{
    int index = vertexID / 2;
    float edge = (vertexID & 1) ? 1 : -1;
    uint first = instanceID * RIBBON_NODE_COUNT;

    float3 center, tangent, binormal;
    GetNodeFrame(instanceID, index, center, tangent, binormal);
    float width = GetNodeWidth(_RibbonNodes[first + index], index, _RibbonNodes[first].release,
                               GetRibbonRandom(instanceID));

    float3 shadow = WorldToShadow(center + binormal * edge * width);
    outPosition = float4(shadow.xy * 2 - 1, shadow.z, 1);
#if UNITY_UV_STARTS_AT_TOP
    outPosition.y *= -1;
#endif
}

void FragShadow() {}

ENDHLSL

    SubShader
    {
        Tags { "RenderType" = "Opaque" "RenderPipeline" = "UniversalPipeline" }

        Pass
        {
            Name "Ribbon"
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
