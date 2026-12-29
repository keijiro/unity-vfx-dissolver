# Dissolver

Dissolver is a real-time visual effect for Unity that takes a webcam feed and
breaks the person in it into flowing ribbons, a flock of folded paper, or other
kinds of fragments.

The screen normally shows the camera input as it is. On a trigger, the picture
freezes into a 3D scene, the camera swings around to the side of the person, and
the body comes apart into fragments that stream away. A glitch then brings back the
live video. The whole sequence takes one, two, or four quarter notes.

## Requirements

- Unity `6000.7.1f1`
- macOS 14 or newer with Metal

The project also contains settings for iOS 17 or newer, but the effect has not
been tested on a device yet.

## Running the project

1. Open the project. The packages come from the "Keijiro" scoped registry, which
   the project already has.
2. If the test videos are missing, the Downloader window opens. Press the
   download button to fetch them, or close the window to use only a webcam.
3. Open `Assets/Main.unity` and enter Play Mode.
4. Choose a webcam or a video from the dropdown. On the first run, the first
   webcam is selected and turns on, if there is one.

To use your own video, place an MP4 file in `Assets/StreamingAssets`.

## Controls

| Control | Function |
| --- | --- |
| Space key, **Dissolve** button | Trigger the effect |
| **Ribbons** / **Flock** / **Blocks** / **Rods** / **Slices** dropdown | Way the body comes apart |
| **BPM** slider | Tempo, from 60 to 200 |
| **1 beat** / **2 beats** / **4 beats** dropdown | Length of the effect in quarter notes |
| Click on the picture | Show or hide the controls |

To trigger the effect from a script, set `DissolveEffect.Style` and call
`DissolveEffect.Trigger()`.

## Documentation

- [Effect](Docs/Effect.md): what the effect should look like, its timeline, and
  how to tune it
- [Architecture](Docs/Architecture.md): how the parts work together
- [Development](Docs/Development.md): how to inspect the effect, measurements,
  and known limitations

## Related packages

- [RVM Core ML](https://github.com/keijiro/unity-rvm-coreml): person matting
- [Depth Anything V2 Core ML](https://github.com/keijiro/unity-depth-anything-v2-coreml):
  depth estimation
