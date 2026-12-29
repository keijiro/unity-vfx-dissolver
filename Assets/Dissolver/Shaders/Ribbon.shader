Shader "Hidden/Dissolver/Ribbon"
{
HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Ribbon.hlsl"
#include "Shading.hlsl"

TEXTURE2D(_FrameTex);
StructuredBuffer<RibbonNode> _RibbonNodes;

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

    float key = SampleShadow(worldPos, normal);
    float ambient = SampleAmbient(worldPos);

    // Bending the normal across the width makes the flat strip look like a curled petal.
    normal = normalize(normal + cross(tangent, normal) * profile.x * 0.6);

    // Silk: the shape light plus an anisotropic highlight along the threads
    float3 albedo = SAMPLE_TEXTURE2D(_FrameTex, sampler_LinearClamp, texCoord).rgb;
    float3 halfway = normalize(KeyLight + view);
    float th = dot(tangent, halfway);
    float sheen = pow(saturate(1 - th * th), 24) * saturate(dot(normal, halfway)) * key;
    float3 silk = ShadeFragment(albedo, normal, ambient, key, sheen);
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

    outPosition = WorldToShadowClip(center + binormal * edge * width);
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
