# Architecture

This document covers what spans several files. The reasoning behind a particular
piece of code is in the comments beside it.

## Overview

```
VideoInput ──frame──> PresentationPipeline ──> MatteGenerator (RVM)
                          │      ▲                  │
VideoView ──trigger,──────┤      └──frame + matte───┘
            style, tempo  │
                          ▼
                    DissolveEffect ──captured frame──> DepthEstimator
                          │        <──────depth──────  (Depth Anything V2)
                          │
                          ├──> Reconstruction.compute ──> surface map, backdrop
                          ├──> Ribbons.compute ─────────> ribbon nodes
                          │    or Pieces.compute ───────> pieces
                          ├──> Occlusion.compute ───────> occlusion volume
                          ├──> Shadow pass of Ribbon
                          │    or Piece ────────────────> shadow map
                          ├──> Passthrough / Backdrop / Body shaders
                          ├──> Ribbon or Piece shader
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
`Trigger()`. Its settings, like the style and the tempo, are plain properties. It can move to another project along with anything that supplies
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
   the surface and spawns the fragments. From then on it only advances the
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
  simulation of the fragments. Only the pattern of the glitch changes in real time.

## Fragments

A style is one of two kinds of fragments:

- **Ribbons** are chains of nodes. `Ribbons.compute` moves them, `Ribbon.hlsl` has their
  shape, and `Ribbon.shader` draws them.
- **Pieces** are the rigid parts that all the other styles are made of. The files are
  `Pieces.compute`, `Piece.hlsl`, and `Piece.shader`.

Both kinds go through the same steps in `DissolveEffectRender.cs`: spawn, advance, splat
into the occlusion volume, and draw into the shadow map and on the screen. They share the
timing in `Common.hlsl`, the air in `Flow.hlsl`, and the light in `Shading.hlsl`.

A new style made of pieces takes a value in `DissolveStyle` and `Common.hlsl`, a cell in
`ReleasePhase`, a spawn kernel with the name of the style, its flight in `AdvectPieces`,
its shape in `GetPiecePoint`, its area in `SplatPieces`, and a size and an index buffer on
the side of C#. The dropdown lists it by itself.

## Surface map

`Reconstruction.compute` writes the surface map. The body and backdrop shaders and
everything that deals with fragments read it.

| Channel | Content |
| --- | --- |
| X | Z of the front shell of the person |
| Y | Z of the back shell of the person |
| Z | Z of the scene behind |
| W | Matte, at the resolution of the map |

The subject and the scene are each defined over the whole frame, including the
places where the other one is visible. The matte is not baked in, so every reader
has to cut out the silhouette. Where the outline is visible, that takes the alpha channel
of the captured frame, which is sharper than the copy in this map.

## Lighting

No light in the scene affects the effect. The shaders share a key light and an
ambient level in `Common.hlsl`, which only add shape to the lighting that the video
already contains.

The fragments block both of them, each in its own way:

- **The key light** goes through a shadow map, which `DissolveEffect` draws with the
  `Shadow` pass of `Ribbon.shader` or `Piece.shader`. It shows which fragment lies in
  front of which.
- **The ambient light** goes through a volume from `Occlusion.compute`, which treats
  the fragments as a cloud. It darkens the inside of the tangle.

Both are updated every frame and cover the same box, which stretches downwind along
with the fragments. Fragments that still belong to the body take part from the beginning
and stand in for it, so the body casts shadows without being drawn into either one.
It doesn't receive any.

## Contracts between files

These have no compile-time check. Change both sides together.

- **Projection.** Anything that replaces the picture has to go through
  `FrameToWorld` in `Common.hlsl`. Its parameters and the camera at rest in
  `DissolveEffect.UpdateCamera` describe the same capture camera.
- **Handover from mesh to fragments.** The body shader hides the surface and the
  compute shaders release the fragments by the same `ReleasePhase` function. A change
  to only one side opens holes or shows the body twice. The pieces also have to fill the
  cells of the lattices in `Common.hlsl`, which that function relies on.
- **Styles.** `DissolveStyle` and the constants in `Common.hlsl` have the same values, and
  the spawn kernels in `Pieces.compute` have the same names.
- **Ribbon layout.** `RibbonNode` and the node count exist in `Ribbon.hlsl` and in
  `DissolveEffectRender.cs`.
- **Piece layout.** The size of `Piece` in `Piece.hlsl` and the order of the vertices in
  `GetCorner` in `Piece.shader` match `DissolveEffectPieces.cs`.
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
  alpha-to-coverage, and the ribbons and the rods taper to less than a pixel.
- `Assets/UI/DefaultTheme.tss` doesn't import the default theme of Unity. A new type
  of control appears without any styling until `Main.uss` provides it.
