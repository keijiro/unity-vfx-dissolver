Shader "Hidden/Dissolver/Ribbon"
{
HLSLINCLUDE

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Common.hlsl"
#include "Ribbon.hlsl"

TEXTURE2D(_FrameTex);
StructuredBuffer<RibbonNode> _RibbonNodes;
float3 _RibbonLife; // Shortest and longest life (xy), phase that ends every life (z)

// Node position with a wave that travels down the ribbon like on a flag. The simulation
// only provides the large curves.
float3 GetNodePosition(uint first, int index, float phase, out float3 side, out float age)
{
    index = clamp(index, 0, RIBBON_NODE_COUNT - 1);
    RibbonNode node = _RibbonNodes[first + index];
    side = node.side;
    age = max(_Phase - node.release, 0);
    float along = index / (RIBBON_NODE_COUNT - 1.0);
    float wave = sin(along * 9 - age * 22 + phase * 2 * PI);
    float amplitude = _Subject.w * 0.035 * smoothstep(0, 0.25, age) * along;
    return node.position + float3(0.3, 0.9, -0.3) * wave * amplitude;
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
    float4 h = Hash4(uint4(instanceID, asuint(_Sweep.w), 0, 5));

    float3 side, dummy1;
    float age, dummy2;
    float3 center = GetNodePosition(first, index, h.w, side, age);
    float3 prev = GetNodePosition(first, index - 1, h.w, dummy1, dummy2);
    float3 next = GetNodePosition(first, index + 1, h.w, dummy1, dummy2);

    // The ribbon starts flat on the surface. The side vector is then roughly horizontal,
    // and the camera ends up looking along it, so a quarter turn presents the flat of the
    // ribbon to the camera. The rest is a loose curl along its length.
    float along = index / (RIBBON_NODE_COUNT - 1.0);
    float curl = sin(along * 5 + h.x * 2 * PI + age * 9) * 0.8 + (h.z - 0.5);
    float twist = smoothstep(0, 0.2, age) * (PI / 2 + curl);
    float3 tangent = SafeNormalize(next - prev);
    float3 binormal = SafeNormalize(side - tangent * dot(side, tangent));
    binormal = binormal * cos(twist) + cross(tangent, binormal) * sin(twist);

    // Width: petal outline, then a taper to nothing at the end of its life. Shrinking
    // instead of fading keeps the ribbons opaque, which needs no sorting. A ribbon only
    // exists from its release, when it takes over from the mesh under it.
    float release = _RibbonNodes[first].release;
    float ribbonAge = max(_Phase - release, 0);
    float outline = pow(saturate(sin(along * PI)), 0.7);
    float life = lerp(_RibbonLife.x, _RibbonLife.y, h.y);
    life = clamp(_RibbonLife.z - release, 1e-3, life);
    float taper = smoothstep(0, 0.02, ribbonAge) * (1 - smoothstep(life * 0.5, life, ribbonAge));
    float width = node.width * outline * taper;

    outWorldPos = center + binormal * edge * width;
    outPosition = TransformWorldToHClip(outWorldPos);
    outTexCoord = node.uv + node.sideUV * edge * width;
    outNormal = cross(binormal, tangent);
    outTangent = tangent;
    outProfile = float2(edge, smoothstep(0, 0.12, age));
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

    // Bending the normal across the width makes the flat strip look like a curled petal.
    normal = normalize(normal + cross(tangent, normal) * profile.x * 0.6);

    // Silk: the shape light plus an anisotropic highlight along the threads
    float3 albedo = SAMPLE_TEXTURE2D(_FrameTex, sampler_LinearClamp, texCoord).rgb;
    float3 halfway = normalize(KeyLight + view);
    float th = dot(tangent, halfway);
    float sheen = pow(saturate(1 - th * th), 24) * saturate(dot(normal, halfway));
    float3 silk = albedo * (ShapeLight(normal) * 1.25) + (albedo * 0.7 + 0.1) * sheen;
    return float4(lerp(albedo, silk, profile.y), 1);
}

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
    }
}
