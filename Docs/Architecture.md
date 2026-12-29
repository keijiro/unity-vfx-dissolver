# Architecture

This document covers what spans several files. The reasoning behind a particular
piece of code is in the comments beside it.

## Overview

```
VideoInput ──frame──> PresentationPipeline ──> MatteGenerator (RVM)
                          │      ▲                  │
VideoView ──trigger,──────┤      └──frame + matte───┘
            tempo         │
                          ▼
                    DissolveEffect ──captured frame──> DepthEstimator
                          │        <──────depth──────  (Depth Anything V2)
                          │
                          ├──> Reconstruction.compute ──> surface map, backdrop
                          ├──> Ribbons.compute ─────────> ribbon nodes
                          ├──> Occlusion.compute ───────> occlusion volume
                          ├──> Shadow pass of Ribbon ───> shadow map
                          ├──> Passthrough / Backdrop / Body / Ribbon shaders
                          └──> GlitchController ──> GlitchFeature (URP)
```

| Location | Role |
| --- | --- |
| `Assets/Video` | Input sources, RVM, and the user interface |
| `Assets/Dissolver` | The effect |
| `Assets/Dissolver/Shaders` | Compute and draw shaders of the effect |
| `Assets/UI` | Layout and styles of the controls |
| `Assets/URP` | Render pipeline settings |

The dependency goes one way. `PresentationPipeline` knows the effect, but the
effect only knows two textures and a method: `LiveFrame`, `Matte`, and
`Trigger()`. It can move to another project along with anything that supplies
these.

## Two ways of running inference

The two models run on different schedules, and this shapes the whole pipeline.

- **RVM runs all the time**, on every video frame it can keep up with. Its output
  contains the frame together with the matte of that same frame.
- **Depth Anything runs once per trigger**, on the frame that came out of RVM.

As a result, the color, the matte, and the depth of a capture always belong to the
same frame. The capture is slightly older than the live picture, so the screen
switches to the captured frame at the trigger and holds it until the depth arrives.

## Life of a trigger

`DissolveEffect` has three states:

1. **Live** draws the input video.
2. **Capturing** draws the captured frame. The depth inference and the readback of
   the position and size of the person run in parallel.
3. **Running** starts when both have arrived. In that one frame, the effect builds
   the surface and spawns the ribbons. From then on it only advances the
   simulation, moves the camera, and draws.

The effect returns to **Live** at phase 1, whichever state it is in. If the
inference takes longer than the effect, or nobody is in the frame, the picture only
freezes for a moment.

## Coordinates

- **Frame UV** addresses the captured frame. The matte, the depth, the surface map,
  and the backdrop all share it. RVM crops its input to 16:9 around the center, so
  the frame is the cropped picture and not the raw input. The live video goes
  through the same crop to stay aligned with it.
- **World space** has the capture camera on the negative Z axis, looking toward +Z.
  The median depth of the person is the plane z = 0, where the frame is two units
  high.
- **Phase** replaces time in everything that belongs to the effect, including the
  ribbon simulation. Only the pattern of the glitch changes in real time.

## Surface map

`Reconstruction.compute` writes the surface map. The body and backdrop shaders and
`Ribbons.compute` read it.

| Channel | Content |
| --- | --- |
| X | Z of the front shell of the person |
| Y | Z of the back shell of the person |
| Z | Z of the scene behind |
| W | Unused |

The subject and the scene are each defined over the whole frame, including the
places where the other one is visible. The matte is not baked in, so every reader
has to cut out the silhouette with the alpha channel of the captured frame.

## Lighting

No light in the scene affects the effect. The shaders share a key light and an
ambient level in `Common.hlsl`, which only add shape to the lighting that the video
already contains.

The ribbons block both of them, each in its own way:

- **The key light** goes through a shadow map, which `DissolveEffect` draws with the
  `Shadow` pass of `Ribbon.shader`. It shows which ribbon lies in front of which.
- **The ambient light** goes through a volume from `Occlusion.compute`, which treats
  the ribbons as a cloud. It darkens the inside of the tangle.

Both are updated every frame and cover the same box, which stretches downwind along
with the ribbons. Ribbons that still lie on the body take part from the beginning
and stand in for it, so the body casts shadows without being drawn into either one.
It doesn't receive any.

## Contracts between files

These have no compile-time check. Change both sides together.

- **Projection.** Anything that replaces the picture has to go through
  `FrameToWorld` in `Common.hlsl`. Its parameters and the camera at rest in
  `DissolveEffect.UpdateCamera` describe the same capture camera.
- **Handover from mesh to ribbons.** The body shader hides the surface and the
  compute shader releases the ribbons by the same `ReleasePhase` function. A change
  to only one side opens holes or shows the body twice.
- **Ribbon layout.** `RibbonNode` and the node count exist in `Ribbon.hlsl` and in
  `DissolveEffectRender.cs`.
- **Grid size.** The cell counts exist in `Grid.hlsl` and in
  `DissolveEffectRender.cs`.
- **Histogram size.** The bin count exists in `Reconstruction.compute` and in
  `DissolveEffectRender.cs`.
- **Frame size.** `PresentationPipeline` and `DissolveEffectRender.cs` both use the
  1280 × 720 output size of RVM, and `Common.hlsl` has its aspect ratio.

## Settings outside the code

The effect depends on these assets, which the code does not mention:

- `Assets/URP/DefaultRenderer.asset` has the `GlitchFeature`, and the main camera
  has the `GlitchController`. Without either one, the effect runs but cuts back to
  the live video without a glitch.
- `Assets/URP/URP.asset` has 4x MSAA. The outline of the body relies on it for
  alpha-to-coverage, and the ribbons taper to less than a pixel.
- `Assets/UI/DefaultTheme.tss` doesn't import the default theme of Unity. A new type
  of control appears without any styling until `Main.uss` provides it.
