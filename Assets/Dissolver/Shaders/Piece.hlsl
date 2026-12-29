#ifndef DISSOLVER_PIECE_INCLUDED
#define DISSOLVER_PIECE_INCLUDED

#include "Common.hlsl"

// Keep the size in sync with DissolveEffect.PieceStride.
struct Piece
{
    float3 origin;   // Center at rest: a point on the plane z = 0 (xy) and a depth (z)
    float release;   // Phase at which it replaces the surface
    float3 extent;   // Half size at rest, in the same space as the origin
    float delay;     // Time between the release and the takeoff
    float3 position; // Current center. For a rod, the center of its far end
    float random;    // The same for pieces that fly as one
    float3 tail;     // Point that trails behind a kite, or the center of the near end of a rod
    float layer;     // Place between the front shell (0) and the back shell (1)
    float2 core;     // Frame UV of the color that the piece has at the outline of the body
};

// Every piece is made of points that run from -1 to 1 along its three axes. These functions
// place them in the world. They are here because the shadows and the occlusion have to come
// from the pieces as drawn.

float GetPieceAge(Piece piece)
{
    return max(_Phase - piece.release - piece.delay, 0);
}

float4 GetPieceRandom(Piece piece)
{
    return Hash4(uint4(asuint(piece.random), asuint(_Sweep.w), 0, 20));
}

// The ribbons only lose their width at the end of their lives, while the pieces shrink in
// two directions on the screen. The square root makes up for it. Without it, the screen
// would be empty before the glitch.
//
// Two styles do without the shorter half of the lives. The kites have the least area to
// lose, and there are only about a hundred slices, so each one that is gone leaves a gap.
float GetPieceScale(Piece piece)
{
    float random = GetPieceRandom(piece).w;
    if (_Style == STYLE_FLOCK || _Style == STYLE_SLICES) random = lerp(0.5, 1, random);
    return sqrt(GetRemainingSize(piece.release, random));
}

// Smooth random numbers along the height of the body. Slices that turn and drift like their
// neighbors form a twisting stack. With independent ones, they were a heap of planks.
float2 GetSliceSway(Piece piece)
{
    float y = (piece.origin.y - _Subject.y) / _Subject.w;
    return float2(SimplexNoiseGrad(float3(y * 1.6, 3, _Sweep.w)).w,
                  SimplexNoiseGrad(float3(y * 1.6, 9, _Sweep.w)).w);
}

float3x3 GetRotation(float3 axis, float angle)
{
    float s, c;
    sincos(angle, s, c);
    float3 a = axis * (1 - c), b = axis * s;
    return float3x3(a.x * axis + float3(c, -b.z, b.y),
                    a.y * axis + float3(b.z, c, -b.x),
                    a.z * axis + float3(-b.y, b.x, c));
}

float3 GetRestCenter(Piece piece)
{
    return FrameToWorld(PlaneToFrame(piece.origin.xy), piece.origin.z);
}

// The kites and the slices follow the surface, so that nothing changes at the release except
// for the cuts. The blocks and the rods have flat faces.
float3 GetRestPoint(Piece piece, float3 corner, Texture2D<float4> map, SamplerState smp)
{
    float2 uv = PlaneToFrame(piece.origin.xy + corner.xy * piece.extent.xy);
    float z = piece.origin.z + corner.z * piece.extent.z;
    float4 surface = map.SampleLevel(smp, uv, 0);
    if (_Style == STYLE_FLOCK)
    {
        z = lerp(surface.x, surface.y, piece.layer);
    }
    else if (_Style == STYLE_SLICES)
    {
        // Outside of the body, a slice collapses into a line. Cutting it out by the matte
        // would leave holes, because the shells don't quite meet at the outline. The vertices
        // of a column have to end up in exactly the same place, or the line would show.
        bool inside = surface.w > 0.5 && all(uv > 0) && all(uv < 1);
        if (!inside)
        {
            uv.y = PlaneToFrame(piece.origin.xy).y;
            surface = map.SampleLevel(smp, uv, 0);
        }
        z = lerp(surface.x, surface.y, inside ? corner.z * 0.5 + 0.5 : 0.5);
    }
    return FrameToWorld(uv, z);
}

// A sheet of paper folded along its spine, which beats its halves like wings. The spine
// follows the path of the flight. All of this is relative to the center.
float3 GetKitePoint(Piece piece, float3 corner, float3 rest)
{
    float4 h = GetPieceRandom(piece);
    float age = GetPieceAge(piece);
    float lift = smoothstep(0, 0.12, age);

    float3 forward = piece.position - piece.tail;
    forward /= max(length(forward), 1e-5);
    float3 side = float3(1, 0, 0) - forward * forward.x;
    side /= max(length(side), 1e-5);
    side = mul(GetRotation(forward, (h.x - 0.5) * 1.6 * lift), side);
    float3 up = cross(forward, side);

    // Wide wings that sweep back and a short tail turn the kite into a swallow. The wings
    // reach higher above the body than below it.
    float flap = (sin(age * lerp(45, 75, h.y) + h.z * 6.283) * 0.8 + 0.35) * lift;
    float along = corner.y < 0 ? corner.y * (1 - 0.9 * lift) : corner.y;
    along -= abs(corner.x) * 0.5 * lift;
    float3 wing = side * (corner.x * cos(flap)) + up * (abs(corner.x) * sin(flap));
    float3 flying = wing * piece.extent.x * (1 + 2 * lift) + forward * along * piece.extent.y;

    return lerp(rest, flying, lift);
}

float3x3 GetTumble(Piece piece)
{
    float4 h = GetPieceRandom(piece);
    float age = GetPieceAge(piece);
    float3x3 tumble = float3x3(1, 0, 0, 0, 1, 0, 0, 0, 1);
    if (_Style == STYLE_BLOCKS)
    {
        float3 axis = normalize(h.xyz - 0.5 + 1e-3);
        tumble = GetRotation(axis, smoothstep(0, 0.5, age) * lerp(2, 7, h.w));
    }
    else if (_Style == STYLE_SLICES)
    {
        // The turn shows the outline of the body, and the tilt shows the cut.
        float ramp = smoothstep(0, 0.4, age);
        float2 angle = GetSliceSway(piece) * float2(1.8, 0.3) + (h.xy - 0.5) * float2(0.4, 0.1);
        tumble = mul(GetRotation(float3(1, 0, 0), angle.y * ramp),
                     GetRotation(float3(0, 1, 0), angle.x * ramp));
    }
    return tumble;
}

float3 GetPiecePoint(Piece piece, float3 corner, Texture2D<float4> map, SamplerState smp)
{
    float3 rest = GetRestPoint(piece, corner, map, smp);
    float3 center = piece.position;
    float3 offset = rest - GetRestCenter(piece);

    if (_Style == STYLE_FLOCK)
    {
        offset = GetKitePoint(piece, corner, offset);
    }
    else if (_Style == STYLE_RODS)
    {
        // Both ends keep their shape, and everything between them stretches.
        float2 uv = PlaneToFrame(piece.origin.xy);
        offset = rest - FrameToWorld(uv, piece.origin.z + corner.z * piece.extent.z);
        center = lerp(piece.tail, piece.position, corner.z * 0.5 + 0.5);
    }
    else
    {
        // The wind draws the slices out into blades.
        if (_Style == STYLE_SLICES) offset.z *= 1 + smoothstep(0, 0.4, GetPieceAge(piece));
        offset = mul(GetTumble(piece), offset);
    }

    return center + offset * GetPieceScale(piece);
}

#endif
