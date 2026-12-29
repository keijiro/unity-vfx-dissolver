using DepthAnythingV2.CoreML;
using UnityEngine;

namespace Dissolver {

// Shows the live video, and on a trigger takes the person in it apart.
//
// The camera sits at the capture position while the video is live. The reconstruction
// projects back to the very same pixels from there, so the effect can replace the video
// with the 3D scene at any moment and only the camera move gives it away.
[RequireComponent(typeof(DepthEstimator))]
public sealed partial class DissolveEffect : MonoBehaviour
{
    enum State { Live, Capturing, Running }

    // Schedule in phase units, where the whole effect runs from 0 to 1. A stage without a
    // start begins with the first frame in 3D.
    const float PushEnd = 0.25f;
    const float OrbitEnd = 0.55f;
    const float ChaseStart = 0.3f;
    const float SweepEnd = 0.48f;
    const float GlitchStart = 0.8f;

    // Subjects smaller than this get a closer camera.
    const float CloseUpSize = 0.9f;

    // Portion of the frame that the subject has to cover
    const float MinCoverage = 0.005f;

    DepthEstimator _estimator;
    State _state;
    bool _depthSubmitted;
    bool _warmedUp;
    double _startTime;
    float _duration;
    float _phase;
    float _readyPhase;
    float _orbitSign = 1;

    // Public members

    // Latest input frame, shown while the effect is not running
    public Texture LiveFrame { get; set; }

    // Latest RVM output: a frame with its own matte in the alpha channel
    public RenderTexture Matte { get; set; }

    // Starts the effect on the latest matte. A trigger in the middle of the effect
    // restarts it with a new capture.
    public void Trigger()
    {
        if (Matte == null || !_estimator.IsReady) return;

        CancelInference();
        CaptureFrame();

        _startTime = Time.timeAsDouble;
        _duration = Beats * 60 / Bpm;
        _activeStyle = Style;
        _phase = 0;
        _orbitSign = -_orbitSign;
        _state = State.Capturing;
        if (_glitch != null) _glitch.Restart();
    }

    // MonoBehaviour implementation

    void OnEnable()
    {
        _estimator = GetComponent<DepthEstimator>();
        _state = State.Live;
        _depthSubmitted = false;
        _warmedUp = false;
        _phase = 0;
        AllocateResources();
    }

    void OnDisable() => ReleaseResources();

    void LateUpdate()
    {
        UpdateState();
        UpdateCamera();
        UpdateGlitch();
        Draw();
    }

    // State machine

    void UpdateState()
    {
        if (_state == State.Live)
        {
            if (!_warmedUp) WarmUp();
            return;
        }

        // The clock starts at the trigger rather than at the end of the inference, so
        // that the effect always lands on the beat.
        _phase = (float)((Time.timeAsDouble - _startTime) / _duration);
        if (_phase >= 1)
        {
            Finish();
            return;
        }

        if (_state == State.Capturing)
        {
            UpdateInference();
            if (_depthSubmitted && _estimator.InferenceTime > 0 && _measured)
            {
                if (_coverage < MinCoverage)
                {
                    Finish();
                    return;
                }
                _readyPhase = _phase;
                BuildSurface();
                SpawnFragments();
                CancelInference();
                _state = State.Running;
            }
        }

        if (_state == State.Running) AdvanceFragments(_phase);
    }

    void Finish()
    {
        CancelInference();
        _phase = 0;
        _state = State.Live;
    }

    // The first inference after loading the model took 0.9 s on an M4 Max, nearly two
    // beats at 120 BPM, against about 15 ms from then on. An empty frame gets it out of
    // the way. The first trigger discards the result.
    void WarmUp() => _warmedUp = _depthSubmitted = _estimator.Process(_frame);

    // The estimator doesn't announce the end of an inference, but Reset clears
    // InferenceTime and Process refuses frames until the reset is done. With a reset
    // after every submission, a nonzero time can only belong to the current one.
    void UpdateInference()
    {
        if (!_depthSubmitted) _depthSubmitted = _estimator.Process(_frame);
        if (string.IsNullOrEmpty(_estimator.LastError)) return;
        Debug.LogError($"Depth inference failed: {_estimator.LastError}", this);
        Finish();
    }

    void CancelInference()
    {
        if (_depthSubmitted) _estimator.Reset();
        _depthSubmitted = false;
    }

    // End of a stage that begins when the surface becomes available. A very late surface
    // still gets a short stage instead of a jump.
    float GetStageEnd(float scheduled) => Mathf.Max(scheduled, _readyPhase + 0.1f);

    // Camera

    // Vertical field of view that fits the whole video frame in the screen
    float GetFieldTangent() =>
        CaptureTan * Mathf.Max(1, FrameAspect / _camera.aspect);

    // Three moves overlap. The camera closes in on the subject while the orbit gathers
    // speed, swoops around it, and then goes after the fragments. All of them start from
    // zero, so the first frame in 3D still matches the video.
    void UpdateCamera()
    {
        _camera.fieldOfView = Mathf.Atan(GetFieldTangent()) * 2 * Mathf.Rad2Deg;

        var rest = new Vector3(0, 0, -CaptureDistance);
        var weight = GetOrbitWeight();

        // The orbit takes its time to get going, so this has to be the first visible move.
        // It lets go as the orbit takes over, because the fragments need the room.
        var push = Mathf.SmoothStep(0, 1, GetProgress(_readyPhase, GetStageEnd(PushEnd)));
        push *= PushIn * (1 - weight);

        // The chase keeps accelerating until the glitch hides it. Easing out at the end
        // would look like giving up on the fragments.
        var chase = GetProgress(Mathf.Max(ChaseStart, _readyPhase), 1);
        chase *= chase;

        // Zero at both ends of the orbit and one in the middle
        var swing = 4 * weight * (1 - weight);

        // The slow drift fills the lull between the orbit and the chase.
        var drift = _state == State.Running ? Mathf.Max(0, _phase - _readyPhase) * 12 : 0;
        var yaw = (OrbitAngle * weight + drift * weight) * _orbitSign;
        var pitch = OrbitPitch * weight - OrbitDip * swing;
        var bank = OrbitBank * (swing - chase) * _orbitSign;
        var rotation = Quaternion.Euler(pitch, yaw, 0);

        // The offset from the subject turns with the camera. Shortening its lateral part
        // brings the subject to the center of the screen, and shortening the distance
        // lets a small figure fill it.
        var offset = rest - (Vector3)_subject;
        offset.x *= 1 - 0.8f * weight;
        offset.y *= 1 - 0.8f * weight;
        offset.z *= Mathf.Lerp(1, Mathf.Clamp(_subject.w / CloseUpSize, 0.5f, 1), weight);
        offset *= 1 - push;

        // Aiming a little downwind leaves room for the fragments.
        var lead = 0.4f * weight + ChaseDistance * chase;
        var target = (Vector3)_subject + Wind.normalized * (_subject.w * lead);
        var position = target + rotation * offset;

        // Turning on the spot looks down the wind. Taking the angle back from the orbit
        // instead would swing the camera upwind, away from the fragments.
        yaw -= ChaseTurn * chase * _orbitSign;
        rotation = Quaternion.Euler(pitch, yaw, bank);

        _camera.transform.SetPositionAndRotation(position, rotation);
    }

    // The move begins when the surface becomes available. Easing over what remains of the
    // schedule absorbs the latency of the inference without a jump.
    float GetOrbitWeight()
    {
        var t = GetProgress(_readyPhase, GetStageEnd(OrbitEnd));
        return t * t * t * (t * (t * 6 - 15) + 10);
    }

    float GetProgress(float start, float end) =>
        _state == State.Running ? Mathf.InverseLerp(start, end, _phase) : 0;

    // Glitch

    // The glitch swells and then dies down within the effect, and the live video comes
    // back under its peak. The last frame of the effect is therefore clean video.
    void UpdateGlitch()
    {
        if (_glitch == null) return;
        var t = _state == State.Running ? Mathf.InverseLerp(GlitchStart, 1, _phase) : 0;
        _glitch.Intensity = Mathf.Sin(Mathf.Sqrt(t) * Mathf.PI);
        _glitch.Reveal = Mathf.SmoothStep(0, 1, Mathf.InverseLerp(0.15f, 0.7f, t));

        var tan = GetFieldTangent();
        var fit = new Vector2(CaptureTan * FrameAspect / (tan * _camera.aspect), CaptureTan / tan);
        _glitch.SetVideo(LiveFrame, GetVideoCrop(LiveFrame), fit);
    }
}

} // namespace Dissolver
