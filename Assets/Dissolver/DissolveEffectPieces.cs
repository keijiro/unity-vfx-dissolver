using UnityEngine;

namespace Dissolver {

// Rigid pieces, which every style except for the ribbons is made of
public sealed partial class DissolveEffect
{
    // At the lower limits of the sizes, the close-up test video takes 31900 kites or 26400
    // blocks. The spawn kernels drop whatever doesn't fit.
    const int PieceCapacity = 32768;
    const int PieceStride = sizeof(float) * 18;

    // Cells of the lattice that the spawn kernels look through. Even with the smallest pieces,
    // they reach 1.6 times the size of the subject to each side.
    const int SpawnGridSize = 320;

    // Columns of vertices that follow the outline of the body along a slice
    const int SliceColumnCount = 256;

    GraphicsBuffer _pieceCounter;
    GraphicsBuffer _pieceBuffer;
    GraphicsBuffer _kiteIndices;
    GraphicsBuffer _boxIndices;
    GraphicsBuffer _sliceIndices;

    void AllocatePieces()
    {
        _pieceCounter = CreateBuffer(1, sizeof(uint));
        _pieceBuffer = CreateBuffer(PieceCapacity, PieceStride);
        _kiteIndices = CreateIndexBuffer(new ushort[] { 0, 1, 2, 0, 2, 3 });
        _boxIndices = CreateIndexBuffer(GetBoxIndices(2));
        _sliceIndices = CreateIndexBuffer(GetBoxIndices(SliceColumnCount));
    }

    void ReleasePieces()
    {
        _pieceCounter?.Dispose();
        _pieceBuffer?.Dispose();
        _kiteIndices?.Dispose();
        _boxIndices?.Dispose();
        _sliceIndices?.Dispose();
    }

    // A closed box along the X axis. GetCorner in Piece.shader has the order of the vertices.
    static ushort[] GetBoxIndices(int columns)
    {
        var ring = new[] { 0, 1, 3, 2 };
        var corners = new[] { 0, 1, 2, 2, 1, 3 };
        var indices = new ushort[((columns - 1) * 4 + 2) * 6];
        var i = 0;
        for (var column = 0; column < columns - 1; column++)
        {
            for (var side = 0; side < 4; side++)
            {
                var (a, b) = (column * 4 + ring[side], column * 4 + ring[(side + 1) % 4]);
                var quad = new[] { a, b, a + 4, b + 4 };
                foreach (var corner in corners) indices[i++] = (ushort)quad[corner];
            }
        }
        foreach (var corner in corners) indices[i++] = (ushort)corner;
        foreach (var corner in corners) indices[i++] = (ushort)((columns - 1) * 4 + corner);
        return indices;
    }

    void SpawnPieces()
    {
        var cs = _pieces;
        SetCommonParameters(cs);

        _pieceCounter.SetData(new uint[1]);
        var kernel = cs.FindKernel($"Spawn{_activeStyle}");
        cs.SetInt("_PieceCapacity", PieceCapacity);
        cs.SetInts("_SpawnGrid", SpawnGridSize, SpawnGridSize);
        cs.SetTexture(kernel, "_FrameTex", _frame);
        cs.SetTexture(kernel, "_SurfaceTex", _surface);
        cs.SetBuffer(kernel, "_PieceCounter", _pieceCounter);
        cs.SetBuffer(kernel, "_Pieces", _pieceBuffer);
        Dispatch(cs, kernel, SpawnGridSize, SpawnGridSize);
    }

    // Edge of the largest cell of the lattice in world units
    float GetPieceSize() => _subject.w * _activeStyle switch
    {
        DissolveStyle.Flock => KiteSize,
        DissolveStyle.Blocks => BlockSize,
        DissolveStyle.Rods => RodSize,
        DissolveStyle.Slices => SliceSize,
        _ => 1
    };
}

} // namespace Dissolver
