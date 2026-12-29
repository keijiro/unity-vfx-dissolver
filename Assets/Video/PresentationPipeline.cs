using System;
using System.Collections;
using Dissolver;
using Rvm.CoreML;
using UnityEngine;
using UnityEngine.InputSystem;

namespace VideoProcessing {

[RequireComponent(typeof(MatteGenerator))]
public sealed class PresentationPipeline : MonoBehaviour
{
    [SerializeField] VideoInput _source = null;
    [SerializeField] VideoView _view = null;
    [SerializeField] DissolveEffect _effect = null;

    MatteGenerator _generator;
    RenderTexture _matte;
    string _lastError;

    void OnEnable()
    {
        _generator = GetComponent<MatteGenerator>();

        // The default output of the generator stores linear colors in 8 bits, which
        // shows banding in the shadows. An sRGB target keeps the captured frame
        // indistinguishable from the video.
        _matte = new RenderTexture(1280, 720, 0, RenderTextureFormat.ARGB32,
                                   RenderTextureReadWrite.sRGB)
            { name = "Video with Matte", wrapMode = TextureWrapMode.Clamp };
        _generator.Output = _matte;

        _source.SynchronizationResetRequested += ResetInput;
        _view.SourceSelectionChanged += _source.SelectSource;
        _view.StyleSelectionChanged += SetStyle;
        _view.TriggerRequested += _effect.Trigger;
        _view.TempoChanged += SetTempo;
        _view.Initialize();
        _view.SetStyles(Enum.GetNames(typeof(DissolveStyle)), (int)_effect.Style);
        _view.SetTempo((int)_effect.Bpm, _effect.Beats);
        StartCoroutine(InitializeSource());
    }

    IEnumerator InitializeSource()
    {
        // iOS lists no cameras until the user grants access.
        if (Application.platform == RuntimePlatform.IPhonePlayer &&
            !Application.HasUserAuthorization(UserAuthorization.WebCam))
            yield return Application.RequestUserAuthorization(UserAuthorization.WebCam);

        _source.Initialize();
        _view.SetSources(_source.SourceNames, _source.SelectedSourceIndex);
        _source.SelectSource(_source.SelectedSourceIndex);
    }

    void OnDisable()
    {
        StopAllCoroutines();
        if (_view != null)
        {
            _view.SourceSelectionChanged -= _source.SelectSource;
            _view.StyleSelectionChanged -= SetStyle;
            _view.TriggerRequested -= _effect.Trigger;
            _view.TempoChanged -= SetTempo;
            _view.Release();
        }
        if (_source != null)
        {
            _source.SynchronizationResetRequested -= ResetInput;
            _source.Release();
        }
        if (_effect != null) (_effect.LiveFrame, _effect.Matte) = (null, null);
        _generator.Output = null;
        Destroy(_matte);
    }

    void SetStyle(int index) => _effect.Style = (DissolveStyle)index;

    void SetTempo(int bpm, int beats) => (_effect.Bpm, _effect.Beats) = (bpm, beats);

    // The live frame stays on screen, which covers the gap when a video loops.
    void ResetInput() => _generator.Reset();

    void LateUpdate()
    {
        if (_generator.LastError != _lastError)
        {
            _lastError = _generator.LastError;
            if (!string.IsNullOrEmpty(_lastError))
                Debug.LogError($"RVM inference failed: {_lastError}", this);
        }

        // RVM is a recurrent network and takes several frames to settle on a clean
        // matte, so it follows the video all the time instead of starting on a trigger.
        if (_source.TryGetFrame(out var frame))
        {
            _effect.LiveFrame = frame;
            _generator.Process(frame);
        }

        // Reset clears InferenceTime but leaves the pixels of the previous source in the
        // output until the first result from the new one arrives.
        _effect.Matte = _generator.InferenceTime > 0 ? _matte : null;

        if (Keyboard.current?.spaceKey.wasPressedThisFrame ?? false) _effect.Trigger();
    }
}

} // namespace VideoProcessing
