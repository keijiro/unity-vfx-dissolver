#ifndef DISSOLVER_GRID_INCLUDED
#define DISSOLVER_GRID_INCLUDED

// Keep in sync with DissolveEffect.GridVertexCount.
#define GRID_COLUMNS 256
#define GRID_ROWS 144

float2 GridVertexToUV(uint vertexID)
{
    static const uint2 corners[6] =
        { uint2(0, 0), uint2(0, 1), uint2(1, 1), uint2(0, 0), uint2(1, 1), uint2(1, 0) };
    uint cell = vertexID / 6;
    uint2 index = uint2(cell % GRID_COLUMNS, cell / GRID_COLUMNS) + corners[vertexID % 6];
    return index / float2(GRID_COLUMNS, GRID_ROWS);
}

#endif
