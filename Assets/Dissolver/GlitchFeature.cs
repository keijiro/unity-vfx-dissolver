using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.RenderGraphModule;
using UnityEngine.Rendering.RenderGraphModule.Util;
using UnityEngine.Rendering.Universal;

namespace Dissolver {

sealed class GlitchPass : ScriptableRenderPass
{
    public GlitchPass() => requiresIntermediateTexture = true;

    public override void RecordRenderGraph(RenderGraph graph, ContextContainer context)
    {
        var camera = context.Get<UniversalCameraData>().camera;
        var controller = camera.GetComponent<GlitchController>();

        var resource = context.Get<UniversalResourceData>();
        if (resource.isActiveTargetBackBuffer) return;

        var source = resource.activeColorTexture;
        var desc = graph.GetTextureDesc(source);
        desc.name = "_GlitchColor";
        desc.clearBuffer = false;
        desc.msaaSamples = MSAASamples.None;
        desc.bindTextureMS = false;
        var dest = graph.CreateTexture(desc);

        var param = new RenderGraphUtils.BlitMaterialParameters
            (source, dest, controller.UpdateMaterial(), 0);
        graph.AddBlitPass(param, passName: "Glitch");

        resource.cameraColor = dest;
    }
}

public sealed class GlitchFeature : ScriptableRendererFeature
{
    GlitchPass _pass;

    public override void Create() =>
        _pass = new GlitchPass { renderPassEvent = RenderPassEvent.AfterRenderingPostProcessing };

    public override void AddRenderPasses(ScriptableRenderer renderer, ref RenderingData data)
    {
        if (data.cameraData.cameraType != CameraType.Game) return;
        if (!data.cameraData.camera.TryGetComponent<GlitchController>(out var controller)) return;
        if (!controller.enabled || !controller.IsActive) return;
        renderer.EnqueuePass(_pass);
    }
}

} // namespace Dissolver
