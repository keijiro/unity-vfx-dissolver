# Effect

This document describes what the effect is meant to look like and which settings
shape it. See [Architecture](Architecture.md) for how it works.

## Concept

A person breaks into fragments. The fragments are not shards but ribbons, or long
and narrow petals. They undulate and stream away, and the viewer should be left
with the impression that the person turned into something organic, trailing in the
wind, and vanished.

The effect is made to be played in time with music. It lasts one, two, or four
quarter notes, which is half a second to two seconds at 120 BPM.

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
| Inference done – 0.90 | The ribbons stream away. Each one lives for 0.32 to 0.60, but not beyond 0.90. |
| 0.30 – 1.00 | The camera goes after the ribbons, faster and faster. |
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
  life of the ribbons later requires moving the glitch as well.
- **A new trigger always wins.** It captures the current frame and starts over, so
  the effect can be repeated on every beat.

The orbit changes sides with every trigger.

The boundaries of the stages are constants in `DissolveEffect.cs`. The pace of the
breakup is in `ReleasePhase` in `Common.hlsl`, the life of the ribbons is in
`DissolveEffectRender.cs`, and the shape of the glitch envelope is in
`DissolveEffect.UpdateGlitch`.

## Tuning

The settings are on the `Dissolver` object in `Assets/Main.unity`. Their values in
the scene take precedence over the defaults in the code. While the project is
playing, the controls on the screen overwrite the tempo and the length only when
someone operates them.

| To change | Adjust |
| --- | --- |
| Calm streams or tangled swirls | The balance between `Wind` and `Turbulence` |
| Speed and direction of the stream | `Wind` |
| Threads or petals | `RibbonWidth` |
| Short scraps or long streamers | `RibbonLength` |
| How clearly the ribbons stand out from each other | `Shadow` |
| How dark the inside of the tangle gets | `Occlusion` |
| How far the camera goes to the side | `OrbitAngle`, `OrbitPitch` |
| A level orbit or a swoop | `OrbitDip`, `OrbitBank` |
| How close the camera gets at first | `PushIn` |
| How far the camera follows the ribbons | `ChaseDistance`, `ChaseTurn` |
| Flat or exaggerated depth | `Relief` |
| Slim or bulky body seen from the side | `Roundness` |

`Wind` is a direction in the captured scene, where +Z points away from the camera.
After the orbit, that direction runs across the screen, which is why the default
wind blows almost straight along it. The framing also shifts downwind to leave
room for the ribbons, and the camera follows them in the same direction.

Lengths, widths, speeds, and the chase are relative to the size of the person in
the frame. A setting that works for a full figure therefore carries over to a
close-up.

## Decisions

- **The background freezes together with the person.** With live video behind the
  ribbons, the real person would still be standing there.
- **The background stays, but dims.** The parallax between the person and the
  background is what makes the switch to 3D noticeable. After that, the ribbons
  need the attention.
- **No pose estimation.** MoveNet was an option in the original plan. The outline of
  the matte already gives the direction of the limbs, which is all the ribbons
  need.
