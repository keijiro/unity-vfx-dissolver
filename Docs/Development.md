# Development

## Inspecting a moment of the effect

The effect is too short to judge by eye while it plays. All of it depends on the
phase, so it can be frozen at any point:

1. Enter Play Mode with a test video.
2. From an editor script, choose the `Style`, set `Bpm` to a tiny value such as 0.001, call
   `Trigger()`, and restore `Bpm`. The duration is fixed at the trigger, so the
   phase now practically stands still.
3. Wait until the state changes to `Running`.
4. Set the private field `_startTime` to
   `Time.timeAsDouble - phase * _duration` through reflection.

Only move forward. The simulation of the fragments has no way back, so an earlier phase needs
a new trigger.

To compare settings, change them while the effect stands still. The ribbons come out
differently with every trigger, even with the same frame and the same random seed. The
style and the sizes of the pieces are exceptions, which need a new trigger.

Compare both test videos after a visual change. One shows a full figure far from the
camera, and the other a close-up that the frame cuts off. Settings that suit one can
easily fail on the other. For the pieces, compare both sides of the orbit as well, by
triggering twice. The key light only reaches one of them, and the solid shapes show a
different picture on each.

## Taking screenshots

Use `ScreenCapture.CaptureScreenshot` in Play Mode.

`unity command capture game_view` doesn't work for this project. It renders the
camera again outside the player loop, where the draw calls that the effect issues
every frame no longer exist. The result shows the controls on a black background.
This was seen with `com.unity.pipeline` 1.2.0.

## Measurements

Taken on an M4 Max in the Editor, with a game view of 1982 × 1185 pixels on a 60 Hz
display and the test videos as input.

| Item | Result |
| --- | --- |
| Trigger to the first frame in 3D | 33 – 50 ms |
| First depth inference after loading the model | about 0.9 s, hidden by a warm-up |
| Average frame time during the effect, all styles | 17 ms |
| Occlusion volume and shadow map on the GPU, per frame, ribbons | 0.24 – 0.40 ms |
| The same for the other styles | 0.15 – 0.35 ms |
| Number of pieces with the default sizes, full figure and close-up | Flock 10000 / 24600, Blocks 2400 / 10900, Rods 900 / 2100, Slices 100 / 70 |
| Length of the effect at 120 BPM, two beats | 953 – 989 ms |
| Length of the effect at 120 BPM, one beat | 486 – 492 ms |

The lengths come out short because the measuring script stalled the frame of the
trigger, and the phase counts from the start of that frame. The frame time is bound by
the display, so it doesn't show the actual load. Of that, only the occlusion volume and
the shadow map have been measured, by running them 200 times in a row.

Triggers on every beat, triggers every 70 ms, a looping video, a change of the source
during playback, and a change of the style with every trigger have also been tested.

## Not verified

- **Webcams.** All tests used video files.
- **iOS devices.** The ribbon count and the resolutions of the reconstruction, the
  occlusion volume, and the shadow map are tuned for a Mac and may be too heavy.
- **Standalone builds.** The project has only run in the Editor.

## Known limitations

- **Several people count as one.** Position, size, and reference depth are measured
  over the whole matte. The camera orbits around the middle of the group.
- **The surface has no gaps in depth.** Where a hand is in front of the torso, the
  surface stretches between them, which shows as streaks during the orbit.
- **The back of the person is a guess** from the outline, with blurred colors from
  the front.
- **The area behind the person is a blur** filled in from the surroundings. It is
  noticeable in close-ups until the backdrop has dimmed.
- **The field of view of the camera is assumed.** With a very wide or very long
  lens, the proportions in depth are off.
- **A person who covers less than 0.5% of the frame is ignored.**
