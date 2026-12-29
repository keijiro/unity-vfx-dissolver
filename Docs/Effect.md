# Effect

This document describes what the effect is meant to look like and which settings
shape it. See [Architecture](Architecture.md) for how it works.

## Concept

A person breaks into fragments, which stream away in the wind and vanish. The camera
goes around to the side at the same time, so what the viewer gets to see is the depth
of the body as it comes apart.

The effect is made to be played in time with music. It lasts one, two, or four
quarter notes, which is half a second to two seconds at 120 BPM.

## Styles

The styles differ in how the body comes apart. Each one makes the depth visible in its
own way.

| Style | Fragments | Impression |
| --- | --- | --- |
| Ribbons | Long and narrow petals that peel off the front and the back | Something organic that undulates and trails in the wind |
| Flock | Folded sheets of paper in seven layers from front to back | A flock of birds that takes wing |
| Blocks | Cubes of three sizes that fill the body, leaving from the far side first | A solid mass that crumbles |
| Rods | Square rods that run through the body from front to back | Depth itself, drawn out into streaks |
| Slices | Horizontal cross sections, which turn and drift like their neighbors | A stack that twists apart and shows the inside |

Everything else is common to all of them, and a new style has to follow the same rules:

- **The camera doesn't know the style.** It follows the wind, so every style flies with
  the same wind as the ribbons.
- **The timing is the same.** The release sweeps over the body by the same function, and
  the lives of the fragments have the same limits. A piece may wait a little between its
  release and its takeoff.
- **The shadows are the same.** Every fragment casts and receives them through the same
  shadow map and occlusion volume.
- **The picture survives the cut.** At its release, a piece shows the same pixels as the
  surface it replaces. It only looks different from the side.

## Timeline

Time is measured as a *phase* that runs from 0 at the trigger to 1 at the end,
whatever the tempo is. The stages overlap on purpose, because at this length a
sequence of separate steps would read as a slideshow.

| Phase | Stage |
| --- | --- |
| 0 | The picture freezes on the captured frame, and the inference starts. |
| Inference done – 0.25 | The camera closes in on the person. |
| Inference done – 0.55 | The camera orbits to the side, dipping and banking on the way. The backdrop loses its color and most of its light. |
| Inference done – 0.48 | The body comes loose, roughly from the head down. |
| Inference done – 0.90 | The fragments stream away. Each one lives for 0.32 to 0.60, but not beyond 0.90. |
| 0.30 – 1.00 | The camera goes after the fragments, faster and faster. |
| 0.80 – 1.00 | The glitch swells and dies down. |
| 0.83 – 0.94 | The live video returns slice by slice under the glitch. |

These rules hold the timeline together:

- **The end is on the beat, not the start of the motion.** The phase counts from
  the trigger, so the latency of the inference shortens the camera move and the
  breakup instead of delaying the end.
- **The breakup starts with the effect.** The body begins to come loose in the first
  frame in 3D, together with the camera move, rather than after it.
- **There is no visible cut.** The first frame in 3D is identical to the frozen
  picture, and the last frame of the effect is clean video.
- **The person is gone before the live video is back.** Moving the release or the
  life of the fragments later requires moving the glitch as well.
- **A new trigger always wins.** It captures the current frame and starts over, so
  the effect can be repeated on every beat.

The orbit changes sides with every trigger.

The boundaries of the stages are constants in `DissolveEffect.cs`. The pace of the
breakup is in `ReleasePhase` in `Common.hlsl`, the life of the fragments is in
`DissolveEffectRender.cs`, and the shape of the glitch envelope is in
`DissolveEffect.UpdateGlitch`.

## Tuning

The settings are on the `Dissolver` object in `Assets/Main.unity`. Their values in
the scene take precedence over the defaults in the code. While the project is
playing, the controls on the screen overwrite the tempo and the length only when
someone operates them.

| To change | Adjust |
| --- | --- |
| The way the body comes apart | `Style` |
| Calm streams or tangled swirls | The balance between `Wind` and `Turbulence` |
| Speed and direction of the stream | `Wind` |
| Threads or petals | `RibbonWidth` |
| Short scraps or long streamers | `RibbonLength` |
| Fine or coarse pieces | `KiteSize`, `BlockSize`, `RodSize`, `SliceSize` |
| How clearly the fragments stand out from each other | `Shadow` |
| How dark the inside of the tangle gets | `Occlusion` |
| How far the camera goes to the side | `OrbitAngle`, `OrbitPitch` |
| A level orbit or a swoop | `OrbitDip`, `OrbitBank` |
| How close the camera gets at first | `PushIn` |
| How far the camera follows the fragments | `ChaseDistance`, `ChaseTurn` |
| Flat or exaggerated depth | `Relief` |
| Slim or bulky body seen from the side | `Roundness` |

`Wind` is a direction in the captured scene, where +Z points away from the camera.
After the orbit, that direction runs across the screen, which is why the default
wind blows almost straight along it. The framing also shifts downwind to leave
room for the fragments, and the camera follows them in the same direction. The rods
ignore `Turbulence`, because they have to stay parallel.

Lengths, widths, speeds, and the chase are relative to the size of the person in
the frame. A setting that works for a full figure therefore carries over to a
close-up.

## Decisions

- **The background freezes together with the person.** With live video behind the
  fragments, the real person would still be standing there.
- **The background stays, but dims.** The parallax between the person and the
  background is what makes the switch to 3D noticeable. After that, the fragments
  need the attention.
- **No pose estimation.** MoveNet was an option in the original plan. The outline of
  the matte already gives the direction of the limbs, which is all the ribbons
  need. The other styles cut the body along regular lattices.
