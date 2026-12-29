using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace Dissolver {

// GPU resources, reconstruction, and drawing
public sealed partial class DissolveEffect
{
    // Matches the output of RVM.
    const int FrameWidth = 1280;
    const int FrameHeight = 720;
    const float FrameAspect = (float)FrameWidth / FrameHeight;

    // The field of view of the capture camera is unknown. This is typical for a webcam;
    // an error only scales the depth of the scene behind.
    const float CaptureFieldOfView = 40;

    // The frame is two units high at this distance.
    static readonly float CaptureTan = Mathf.Tan(CaptureFieldOfView * Mathf.Deg2Rad / 2);
    static readonly float CaptureDistance = 1 / CaptureTan;

    const int SurfaceWidth = 512;
    const int SurfaceHeight = 288;
    const int MeasureWidth = 160;
    const int MeasureHeight = 90;
    const int SeedWidth = 256;
    const int SeedHeight = 144;

    const int RibbonCount = 4096;
    const int RibbonNodeCount = 48;
    const int RibbonNodeStride = sizeof(float) * 12;
    const int GridVertexCount = 256 * 144 * 6;

    // The wind mostly blows along the Z axis, where the fragments need more room.
    static readonly Vector3Int OcclusionGrid = new Vector3Int(64, 64, 128);
    const int ShadowMapSize = 2048;

    // Shortest and longest life of a fragment, and the phase that ends every life. Every
    // fragment is gone before the glitch has brought back the whole of the live video. The
    // ones that come loose early need a long life, or the screen would be empty by the
    // time the glitch sets in.
    static readonly Vector3 FragmentLife = new Vector3(0.32f, 0.6f, 0.9f);

    // Upper limit of a simulation step in phase units
    const float MaxStepLength = 1.0f / 100;

    GlitchController _glitch;
    MaterialPropertyBlock _props;
    (Material passthrough, Material backdrop, Material body,
     Material ribbon, Material piece) _materials;
    RenderTexture _frame;
    RenderTexture _surface;
    RenderTexture _backdrop;
    RenderTexture _density;
    RenderTexture _occlusionVolume;
    RenderTexture _shadowMap;
    GraphicsBuffer _measurement;
    GraphicsBuffer _histogram;
    GraphicsBuffer _reference;
    GraphicsBuffer _seedCounter;
    GraphicsBuffer _seeds;
    GraphicsBuffer _ribbonNodes;
    GraphicsBuffer _ribbonIndices;
    GraphicsBuffer _fragmentAreas;
    CommandBuffer _shadowCommands;

    // Center and size of the subject in world units
    Vector4 _subject = new Vector4(0, 0, 0, 1);
    float _coverage;
    float _seed;
    float _simulatedPhase;
    int _measureGeneration;
    bool _measured;

    // Style of the running effect. The property may change in the middle of it.
    DissolveStyle _activeStyle;

    // Resources

    void AllocateResources()
    {
        _glitch = _camera.GetComponent<GlitchController>();
        _props = new MaterialPropertyBlock();
        _materials = (new Material(_passthroughShader), new Material(_backdropShader),
                      new Material(_bodyShader), new Material(_ribbonShader),
                      new Material(_pieceShader));

        _frame = new RenderTexture(FrameWidth, FrameHeight, 0, RenderTextureFormat.ARGB32,
                                   RenderTextureReadWrite.sRGB)
            { name = "Dissolver Frame", wrapMode = TextureWrapMode.Clamp,
              filterMode = FilterMode.Trilinear, useMipMap = true };
        _frame.Create();
        _surface = CreateMap("Dissolver Surface");
        _backdrop = CreateMap("Dissolver Backdrop");

        _measurement = CreateBuffer(5, sizeof(uint));
        _histogram = CreateBuffer(1024, sizeof(uint));
        _histogram.SetData(new uint[1024]);
        _reference = CreateBuffer(1, sizeof(float));
        _seedCounter = CreateBuffer(1, sizeof(uint));
        _seeds = CreateBuffer(SeedWidth * SeedHeight, sizeof(float) * 2);
        _ribbonNodes = CreateBuffer(RibbonCount * RibbonNodeCount, RibbonNodeStride);

        // Triangles of one ribbon; every instance shares them.
        var corners = new[] { 0, 1, 2, 2, 1, 3 };
        var indices = new ushort[(RibbonNodeCount - 1) * 6];
        for (var i = 0; i < indices.Length; i++)
            indices[i] = (ushort)(i / 6 * 2 + corners[i % 6]);
        _ribbonIndices = CreateIndexBuffer(indices);

        AllocatePieces();

        var cellCount = OcclusionGrid.x * OcclusionGrid.y * OcclusionGrid.z;
        _fragmentAreas = CreateBuffer(cellCount, sizeof(uint));
        _fragmentAreas.SetData(new uint[cellCount]);
        _density = CreateVolume("Dissolver Density");
        _occlusionVolume = CreateVolume("Dissolver Occlusion");

        _shadowMap = new RenderTexture(ShadowMapSize, ShadowMapSize, 32, RenderTextureFormat.Shadowmap)
            { name = "Dissolver Shadow Map", filterMode = FilterMode.Bilinear };
        _shadowMap.Create();
        _shadowCommands = new CommandBuffer { name = "Dissolver Shadow Map" };
    }

    void ReleaseResources()
    {
        _measureGeneration++;
        Destroy(_materials.passthrough);
        Destroy(_materials.backdrop);
        Destroy(_materials.body);
        Destroy(_materials.ribbon);
        Destroy(_materials.piece);
        Destroy(_frame);
        Destroy(_surface);
        Destroy(_backdrop);
        Destroy(_density);
        Destroy(_occlusionVolume);
        Destroy(_shadowMap);
        _measurement?.Dispose();
        _histogram?.Dispose();
        _reference?.Dispose();
        _seedCounter?.Dispose();
        _seeds?.Dispose();
        _ribbonNodes?.Dispose();
        _ribbonIndices?.Dispose();
        _fragmentAreas?.Dispose();
        ReleasePieces();
        _shadowCommands?.Dispose();
    }

    // Half floats are enough because the map holds offsets from the subject plane, which
    // are small where precision matters, rather than distances from the camera.
    static RenderTexture CreateMap(string name)
    {
        var map = new RenderTexture(GetMapDescriptor(SurfaceWidth, SurfaceHeight))
            { name = name, wrapMode = TextureWrapMode.Clamp };
        map.Create();
        return map;
    }

    static RenderTexture CreateVolume(string name)
    {
        var desc = GetMapDescriptor(OcclusionGrid.x, OcclusionGrid.y, RenderTextureFormat.RHalf);
        desc.dimension = TextureDimension.Tex3D;
        desc.volumeDepth = OcclusionGrid.z;
        var volume = new RenderTexture(desc)
            { name = name, wrapMode = TextureWrapMode.Clamp, filterMode = FilterMode.Bilinear };
        volume.Create();
        return volume;
    }

    static RenderTextureDescriptor GetMapDescriptor
      (int width, int height, RenderTextureFormat format = RenderTextureFormat.ARGBHalf) =>
        new RenderTextureDescriptor(width, height, format, 0)
            { enableRandomWrite = true, sRGB = false };

    static GraphicsBuffer CreateBuffer(int count, int stride) =>
        new GraphicsBuffer(GraphicsBuffer.Target.Structured, count, stride);

    static GraphicsBuffer CreateIndexBuffer(ushort[] indices)
    {
        var buffer = new GraphicsBuffer(GraphicsBuffer.Target.Index, indices.Length, sizeof(ushort));
        buffer.SetData(indices);
        return buffer;
    }

    // Capture

    void CaptureFrame()
    {
        Graphics.Blit(Matte, _frame);
        _seed = Random.Range(0.0f, 100.0f);

        // The camera needs the position of the subject on the CPU. The readback runs in
        // parallel with the depth inference, which takes longer.
        _measurement.SetData(new uint[5]);
        var kernel = _reconstruction.FindKernel("MeasureMatte");
        _reconstruction.SetTexture(kernel, "_FrameTex", _frame);
        _reconstruction.SetBuffer(kernel, "_Measurement", _measurement);
        Dispatch(_reconstruction, kernel, MeasureWidth, MeasureHeight);

        _measured = false;
        var generation = ++_measureGeneration;
        AsyncGPUReadback.Request(_measurement, request =>
        {
            if (generation != _measureGeneration || request.hasError) return;
            var data = request.GetData<uint>();
            SetSubject(data[0], data[1], data[2], data[3], data[4]);
            _measured = true;
        });
    }

    void SetSubject(float count, float sumX, float sumY, float sumXX, float sumYY)
    {
        _coverage = count / (MeasureWidth * MeasureHeight);
        if (count == 0) return;
        var mean = new Vector2(sumX, sumY) / count;
        var variance = new Vector2(sumXX, sumYY) / count - mean * mean;
        var scale = 2.0f / MeasureHeight;

        // Twice the standard deviation ignores the odd stray pixel in the matte, which
        // would blow up a bounding box.
        _subject = new Vector4(
            (mean.x + 0.5f) * scale - FrameAspect,
            (mean.y + 0.5f) * scale - 1,
            0,
            2 * Mathf.Sqrt(variance.x + variance.y) * scale
        );
    }

    // Reconstruction

    void BuildSurface()
    {
        var cs = _reconstruction;
        SetCommonParameters(cs);

        var kernel = cs.FindKernel("BuildHistogram");
        cs.SetTexture(kernel, "_FrameTex", _frame);
        cs.SetTexture(kernel, "_DepthTex", _estimator.Output);
        cs.SetBuffer(kernel, "_Histogram", _histogram);
        Dispatch(cs, kernel, SurfaceWidth, SurfaceHeight);

        kernel = cs.FindKernel("FindReference");
        cs.SetBuffer(kernel, "_Histogram", _histogram);
        cs.SetBuffer(kernel, "_ReferenceOut", _reference);
        cs.Dispatch(kernel, 1, 1, 1);

        var subject = GetTemporaryMap(SurfaceWidth, SurfaceHeight);
        var scene = GetTemporaryMap(SurfaceWidth, SurfaceHeight);
        var color = GetTemporaryMap(SurfaceWidth, SurfaceHeight);
        kernel = cs.FindKernel("SplitLayers");
        cs.SetTexture(kernel, "_FrameTex", _frame);
        cs.SetTexture(kernel, "_DepthTex", _estimator.Output);
        cs.SetTexture(kernel, "_SubjectOut", subject);
        cs.SetTexture(kernel, "_SceneOut", scene);
        cs.SetTexture(kernel, "_SceneColorOut", color);
        Dispatch(cs, kernel, SurfaceWidth, SurfaceHeight);

        var filledSubject = FillHoles(subject);
        var filledScene = FillHoles(scene);
        var filledColor = FillHoles(color);
        var thickness = SolveThickness();

        kernel = cs.FindKernel("ComposeSurface");
        cs.SetTexture(kernel, "_FrameTex", _frame);
        cs.SetFloat("_Relief", Relief);
        cs.SetFloat("_Roundness", Roundness);
        cs.SetBuffer(kernel, "_Reference", _reference);
        cs.SetTexture(kernel, "_SubjectTex", filledSubject);
        cs.SetTexture(kernel, "_SceneTex", filledScene);
        cs.SetTexture(kernel, "_SceneColorTex", filledColor);
        cs.SetTexture(kernel, "_SceneWeightTex", color);
        cs.SetTexture(kernel, "_ThicknessTex", thickness);
        cs.SetInts("_ThicknessSize", thickness.width, thickness.height);
        cs.SetTexture(kernel, "_SurfaceOut", _surface);
        cs.SetTexture(kernel, "_BackdropOut", _backdrop);
        Dispatch(cs, kernel, SurfaceWidth, SurfaceHeight);

        foreach (var rt in new[] { subject, scene, color, filledSubject, filledScene,
                                   filledColor, thickness })
            RenderTexture.ReleaseTemporary(rt);
    }

    // Returns a new temporary map and leaves the source to the caller.
    RenderTexture FillHoles(RenderTexture source)
    {
        var cs = _reconstruction;
        var levels = new List<RenderTexture> { source };

        var pull = cs.FindKernel("PullHoles");
        while (levels[^1].width > 1 || levels[^1].height > 1)
        {
            var fine = levels[^1];
            var next = GetTemporaryMap((fine.width + 1) / 2, (fine.height + 1) / 2);
            cs.SetInts("_LayerSize", fine.width, fine.height);
            cs.SetTexture(pull, "_LayerTex", fine);
            cs.SetTexture(pull, "_LayerOut", next);
            Dispatch(cs, pull, next.width, next.height);
            levels.Add(next);
        }

        var push = cs.FindKernel("PushHoles");
        var coarse = levels[^1];
        for (var i = levels.Count - 2; i >= 0; i--)
        {
            var filled = GetTemporaryMap(levels[i].width, levels[i].height);
            cs.SetTexture(push, "_LayerTex", levels[i]);
            cs.SetTexture(push, "_CoarseTex", coarse);
            cs.SetTexture(push, "_LayerOut", filled);
            Dispatch(cs, push, filled.width, filled.height);
            RenderTexture.ReleaseTemporary(coarse);
            if (i > 0) RenderTexture.ReleaseTemporary(levels[i]);
            coarse = filled;
        }
        return coarse;
    }

    RenderTexture SolveThickness()
    {
        // The coarsest grid is small enough to converge from scratch. Each finer grid
        // only has to settle the details that it adds.
        const int Levels = 4;
        const int CoarseIterations = 64;
        const int FineIterations = 24;

        var cs = _reconstruction;
        var init = cs.FindKernel("InitThickness");
        var relax = cs.FindKernel("RelaxThickness");
        var current = GetThicknessMap(1, 1);
        var previous = RenderTexture.active;
        Graphics.SetRenderTarget(current);
        GL.Clear(false, true, Color.clear);
        RenderTexture.active = previous;

        for (var level = 0; level < Levels; level++)
        {
            var (width, height) = (32 << level, 18 << level);
            var next = GetThicknessMap(width, height);
            cs.SetInts("_ThicknessSize", current.width, current.height);
            cs.SetTexture(init, "_FrameTex", _frame);
            cs.SetTexture(init, "_ThicknessTex", current);
            cs.SetTexture(init, "_ThicknessOut", next);
            Dispatch(cs, init, width, height);
            RenderTexture.ReleaseTemporary(current);
            current = next;

            next = GetThicknessMap(width, height);
            for (var i = 0; i < (level == 0 ? CoarseIterations : FineIterations); i++)
            {
                cs.SetTexture(relax, "_ThicknessTex", current);
                cs.SetTexture(relax, "_ThicknessOut", next);
                Dispatch(cs, relax, width, height);
                (current, next) = (next, current);
            }
            RenderTexture.ReleaseTemporary(next);
        }
        return current;
    }

    static RenderTexture GetTemporaryMap(int width, int height)
    {
        var map = RenderTexture.GetTemporary(GetMapDescriptor(width, height));
        map.filterMode = FilterMode.Bilinear;
        map.wrapMode = TextureWrapMode.Clamp;
        return map;
    }

    static RenderTexture GetThicknessMap(int width, int height) =>
        RenderTexture.GetTemporary(GetMapDescriptor(width, height, RenderTextureFormat.RGFloat));

    // Fragments

    // The styles differ in the shape and the flight of their fragments, but all of them go
    // through the same steps.

    void SpawnFragments()
    {
        if (_activeStyle == DissolveStyle.Ribbons) SpawnRibbons(); else SpawnPieces();
        _simulatedPhase = _readyPhase;
    }

    void SpawnRibbons()
    {
        var cs = _ribbons;
        SetCommonParameters(cs);

        _seedCounter.SetData(new uint[1]);
        var kernel = cs.FindKernel("CollectSeeds");
        cs.SetInts("_SeedGrid", SeedWidth, SeedHeight);
        cs.SetTexture(kernel, "_FrameTex", _frame);
        cs.SetBuffer(kernel, "_SeedCounter", _seedCounter);
        cs.SetBuffer(kernel, "_Seeds", _seeds);
        Dispatch(cs, kernel, SeedWidth, SeedHeight);

        kernel = cs.FindKernel("SpawnRibbons");
        cs.SetInt("_RibbonCount", RibbonCount);
        cs.SetVector("_RibbonShape", new Vector2(RibbonLength, RibbonWidth));
        cs.SetTexture(kernel, "_FrameTex", _frame);
        cs.SetTexture(kernel, "_SurfaceTex", _surface);
        cs.SetBuffer(kernel, "_SeedCounter", _seedCounter);
        cs.SetBuffer(kernel, "_Seeds", _seeds);
        cs.SetBuffer(kernel, "_RibbonNodes", _ribbonNodes);
        Dispatch(cs, kernel, RibbonCount, 1);
    }

    // The simulation runs on the phase instead of on time, so the shapes don't depend on
    // the tempo or the frame rate. It splits long intervals but always ends exactly on
    // the current phase, because leftovers of a fixed step would show up as judder.
    void AdvanceFragments(float phase)
    {
        var start = _simulatedPhase;
        _simulatedPhase = phase;
        if (phase <= start) return;

        var ribbons = _activeStyle == DissolveStyle.Ribbons;
        var cs = ribbons ? _ribbons : _pieces;
        var kernel = cs.FindKernel(ribbons ? "AdvectRibbons" : "AdvectPieces");
        var steps = Mathf.CeilToInt((phase - start) / MaxStepLength);
        var length = (phase - start) / steps;
        cs.SetVector("_Wind", Wind);
        cs.SetFloat("_Turbulence", Turbulence);
        cs.SetFloat("_StepLength", length);
        SetFragmentBuffers(cs, kernel);
        for (var i = 1; i <= steps; i++)
        {
            cs.SetFloat("_StepPhase", start + length * i);
            Dispatch(cs, kernel, ribbons ? RibbonCount : PieceCapacity, 1);
        }
    }

    void SetFragmentBuffers(ComputeShader cs, int kernel)
    {
        if (_activeStyle == DissolveStyle.Ribbons)
        {
            cs.SetBuffer(kernel, "_RibbonNodes", _ribbonNodes);
            return;
        }
        cs.SetBuffer(kernel, "_PieceCounter", _pieceCounter);
        cs.SetBuffer(kernel, "_Pieces", _pieceBuffer);
    }

    // What to draw, both on the screen and in the shadow map
    (Material material, GraphicsBuffer indices, int count) GetFragments() => _activeStyle switch
    {
        DissolveStyle.Flock => (_materials.piece, _kiteIndices, PieceCapacity),
        DissolveStyle.Blocks => (_materials.piece, _boxIndices, PieceCapacity),
        DissolveStyle.Rods => (_materials.piece, _boxIndices, PieceCapacity),
        DissolveStyle.Slices => (_materials.piece, _sliceIndices, SpawnGridSize),
        _ => (_materials.ribbon, _ribbonIndices, RibbonCount)
    };

    // Shading

    // Box that contains the fragments, stretching downwind along with them. The fastest ones
    // get 1.4 times the wind in AdvectRibbons and AdvectPieces. The turbulence can still
    // carry a few out of the box, but up to phase 0.8 that was at most 0.2% of the ribbon
    // nodes and 0.7% of the kites in both test videos.
    Bounds GetShadedBounds()
    {
        var bounds = new Bounds(_subject, Vector3.one * (_subject.w * 3));
        var reach = Wind * (_subject.w * _phase * 1.4f);
        bounds.Encapsulate(new Bounds(bounds.center + reach, bounds.size));
        return bounds;
    }

    void UpdateOcclusion(Bounds bounds)
    {
        var cs = _occlusion;
        SetCommonParameters(cs);
        cs.SetFloat("_Phase", _phase);
        cs.SetVector("_FragmentLife", FragmentLife);
        cs.SetVector("_ShadeOrigin", bounds.min);
        cs.SetVector("_ShadeExtent", bounds.size);
        cs.SetInts("_GridSize", OcclusionGrid.x, OcclusionGrid.y, OcclusionGrid.z);

        var ribbons = _activeStyle == DissolveStyle.Ribbons;
        var kernel = cs.FindKernel(ribbons ? "SplatRibbons" : "SplatPieces");
        cs.SetInt("_RibbonCount", RibbonCount);
        cs.SetInt("_PieceCapacity", PieceCapacity);
        SetFragmentBuffers(cs, kernel);
        if (!ribbons) cs.SetTexture(kernel, "_SurfaceTex", _surface);
        cs.SetBuffer(kernel, "_AreaBuffer", _fragmentAreas);
        Dispatch(cs, kernel, ribbons ? RibbonCount : PieceCapacity, 1);

        kernel = cs.FindKernel("ResolveDensity");
        cs.SetBuffer(kernel, "_AreaBuffer", _fragmentAreas);
        cs.SetTexture(kernel, "_DensityOut", _density);
        Dispatch(cs, kernel, OcclusionGrid.x, OcclusionGrid.y, OcclusionGrid.z);

        kernel = cs.FindKernel("GatherOcclusion");
        cs.SetFloat("_Occlusion", Occlusion);
        cs.SetTexture(kernel, "_DensityTex", _density);
        cs.SetTexture(kernel, "_OcclusionOut", _occlusionVolume);
        Dispatch(cs, kernel, OcclusionGrid.x, OcclusionGrid.y, OcclusionGrid.z);
    }

    // The shadows of URP would need a light in the scene that agrees with the key light in
    // the shaders, and would fit the shadow map to the camera instead of to the fragments.
    void DrawShadowMap()
    {
        var (material, indices, count) = GetFragments();
        _shadowCommands.Clear();
        _shadowCommands.SetRenderTarget(_shadowMap);
        _shadowCommands.ClearRenderTarget(true, false, Color.clear);
        _shadowCommands.DrawProcedural(indices, Matrix4x4.identity, material,
                                       material.FindPass("Shadow"),
                                       MeshTopology.Triangles, indices.count, count, _props);
        Graphics.ExecuteCommandBuffer(_shadowCommands);
    }

    // Drawing

    void Draw()
    {
        if (_state != State.Running)
        {
            // The capture freezes the picture until the depth arrives. The live video
            // would run ahead and then jump back to the captured frame.
            Texture video = _state == State.Live ? LiveFrame : _frame;
            if (video == null) return;
            _props.Clear();
            SetCommonParameters();
            _props.SetTexture("_VideoTex", video);
            _props.SetVector("_VideoCrop", GetVideoCrop(video));
            Graphics.RenderPrimitives(GetRenderParams(_materials.passthrough),
                                      MeshTopology.Triangles, 6);
            return;
        }

        var orbit = GetOrbitWeight();
        _props.Clear();
        SetCommonParameters();
        _props.SetTexture("_FrameTex", _frame);
        _props.SetTexture("_SurfaceTex", _surface);
        _props.SetTexture("_BackdropTex", _backdrop);
        _props.SetBuffer("_RibbonNodes", _ribbonNodes);
        _props.SetBuffer("_PieceCounter", _pieceCounter);
        _props.SetBuffer("_Pieces", _pieceBuffer);
        _props.SetInteger("_PieceColumns", _activeStyle == DissolveStyle.Slices ? SliceColumnCount : 2);
        _props.SetFloat("_OrbitWeight", orbit);
        _props.SetFloat("_BackdropLevel", Mathf.Lerp(1, 0.04f, Mathf.Sqrt(orbit)));
        _props.SetVector("_FragmentLife", FragmentLife);

        var bounds = GetShadedBounds();
        _props.SetVector("_ShadeOrigin", bounds.min);
        _props.SetVector("_ShadeExtent", bounds.size);
        UpdateOcclusion(bounds);
        DrawShadowMap();
        _props.SetTexture("_OcclusionTex", _occlusionVolume);
        _props.SetTexture("_ShadowTex", _shadowMap);
        _props.SetFloat("_Shadow", Shadow);

        Graphics.RenderPrimitives(GetRenderParams(_materials.backdrop),
                                  MeshTopology.Triangles, GridVertexCount);
        if (_phase < GetStageEnd(SweepEnd))
            Graphics.RenderPrimitives(GetRenderParams(_materials.body),
                                      MeshTopology.Triangles, GridVertexCount, 2);
        var (material, indices, count) = GetFragments();
        Graphics.RenderPrimitivesIndexed(GetRenderParams(material), MeshTopology.Triangles,
                                         indices, indices.count, 0, count);
    }

    RenderParams GetRenderParams(Material material) =>
        new RenderParams(material)
        {
            camera = _camera,
            matProps = _props,
            worldBounds = new Bounds(Vector3.zero, Vector3.one * 1000)
        };

    // Center crop to the aspect ratio of the frame, the same as RVM does
    static Vector2 GetVideoCrop(Texture video)
    {
        if (video == null) return Vector2.one;
        var aspect = (float)video.width / video.height;
        return aspect > FrameAspect ? new Vector2(FrameAspect / aspect, 1) :
                                      new Vector2(1, aspect / FrameAspect);
    }

    // Shared shader parameters

    // The first release coincides with the first frame in 3D. Any earlier, and that frame
    // would already have holes and fragments in flight, which shows as a jump.
    Vector4 SweepVector => new Vector4(_readyPhase, GetStageEnd(SweepEnd), 0.4f, _seed);

    void SetCommonParameters(ComputeShader cs)
    {
        cs.SetFloat("_CaptureTan", CaptureTan);
        cs.SetFloat("_CaptureDistance", CaptureDistance);
        cs.SetVector("_Subject", _subject);
        cs.SetVector("_Sweep", SweepVector);
        cs.SetInt("_Style", (int)_activeStyle);
        cs.SetFloat("_PieceSize", GetPieceSize());
    }

    void SetCommonParameters()
    {
        _props.SetFloat("_CaptureTan", CaptureTan);
        _props.SetFloat("_CaptureDistance", CaptureDistance);
        _props.SetVector("_Subject", _subject);
        _props.SetVector("_Sweep", SweepVector);
        _props.SetInteger("_Style", (int)_activeStyle);
        _props.SetFloat("_PieceSize", GetPieceSize());
        _props.SetFloat("_Phase", _phase);
    }

    static void Dispatch(ComputeShader cs, int kernel, int width, int height, int depth = 1)
    {
        cs.GetKernelThreadGroupSizes(kernel, out var x, out var y, out var z);
        cs.SetVector("_OutputSize", new Vector2(width, height));
        cs.Dispatch(kernel, (width + (int)x - 1) / (int)x, (height + (int)y - 1) / (int)y,
                    (depth + (int)z - 1) / (int)z);
    }
}

} // namespace Dissolver
