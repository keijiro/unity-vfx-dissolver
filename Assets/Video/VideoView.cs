using System;
using System.Collections.Generic;
using System.Linq;
using UnityEngine;
using UnityEngine.UIElements;

namespace VideoProcessing {

[RequireComponent(typeof(PanelRenderer))]
public sealed class VideoView : MonoBehaviour
{
    const float MobileReferenceDpi = 160;

    // Lengths of the effect offered in the dropdown, in quarter notes
    static readonly int[] LengthChoices = { 1, 2, 4 };

    readonly List<string> _sourceChoices = new();
    readonly List<string> _styleChoices = new();
    PanelRenderer _panelRenderer;
    DropdownField _sourceDropdown;
    DropdownField _styleDropdown;
    Button _triggerButton;
    SliderInt _bpmSlider;
    DropdownField _lengthDropdown;
    VisualElement _screen;
    bool _controlsHidden;
    int _uiVersion = -1;
    int _selectedSourceIndex = -1;
    int _selectedStyleIndex;
    int _bpm = 120;
    int _beats = 1;

    internal event Action<int> SourceSelectionChanged;
    internal event Action<int> StyleSelectionChanged;
    internal event Action TriggerRequested;
    internal event Action<int, int> TempoChanged;

    internal void Initialize()
    {
        _uiVersion = -1;
        _panelRenderer = GetComponent<PanelRenderer>();

        // The panel's 96 DPI reference suits a desktop display, but an iPhone
        // 15 Pro Max reports 460 DPI, which scales the layout 4.8x and leaves
        // it a 580 x 270 canvas. Treating a UI pixel as an iOS point (about
        // 1/160 inch) gives the layout room. The check is false in the Editor,
        // so the shared asset is never modified there.
        if (Application.platform == RuntimePlatform.IPhonePlayer)
            _panelRenderer.panelSettings.referenceDpi = MobileReferenceDpi;

        _panelRenderer.RegisterUIReloadCallback(OnUIReload);
    }

    internal void Release()
    {
        if (_panelRenderer != null)
            _panelRenderer.UnregisterUIReloadCallback(OnUIReload);
        _panelRenderer = null;
        UnbindUI();
    }

    internal void SetSources(IReadOnlyList<string> choices, int selectedIndex)
    {
        _sourceChoices.Clear();
        if (choices != null)
        {
            for (var index = 0; index < choices.Count; index++)
                _sourceChoices.Add(choices[index]);
        }
        _selectedSourceIndex = selectedIndex;
        BindSourceDropdown();
    }

    internal void SetSelectedSource(int index)
    {
        _selectedSourceIndex = index;
        if (_sourceDropdown == null) return;
        if (index >= 0 && index < _sourceChoices.Count)
            _sourceDropdown.SetValueWithoutNotify(_sourceChoices[index]);
        else
            _sourceDropdown.SetValueWithoutNotify(string.Empty);
    }

    internal void SetStyles(IEnumerable<string> choices, int selectedIndex)
    {
        _styleChoices.Clear();
        _styleChoices.AddRange(choices);
        _selectedStyleIndex = selectedIndex;
        BindStyleDropdown();
    }

    internal void SetTempo(int bpm, int beats)
    {
        (_bpm, _beats) = (bpm, beats);
        if (_screen == null) return;
        _bpmSlider.SetValueWithoutNotify(_bpm);

        // The inspector also accepts lengths that the dropdown doesn't offer. Setting the
        // label rather than an index shows them all the same.
        _lengthDropdown.SetValueWithoutNotify(GetLengthLabel(_beats));
    }

    static string GetLengthLabel(int beats) => beats == 1 ? "1 beat" : $"{beats} beats";

    void OnScreenClick(ClickEvent evt)
    {
        if (evt.target != _screen || evt.button != 0) return;
        _controlsHidden = !_controlsHidden;
        _screen.EnableInClassList("controls-hidden", _controlsHidden);
    }

    void OnUIReload(PanelRenderer renderer, VisualElement root, int version)
    {
        if (root == null || version == _uiVersion) return;
        _uiVersion = version;

        UnbindUI();
        _screen = root.Q("root");
        _screen.RegisterCallback<ClickEvent>(OnScreenClick);
        _screen.EnableInClassList("controls-hidden", _controlsHidden);
        _sourceDropdown = root.Q<DropdownField>("sourceDropdown");
        _styleDropdown = root.Q<DropdownField>("styleDropdown");
        _triggerButton = root.Q<Button>("triggerButton");
        _bpmSlider = root.Q<SliderInt>("bpmSlider");
        _lengthDropdown = root.Q<DropdownField>("lengthDropdown");
        _lengthDropdown.choices = LengthChoices.Select(GetLengthLabel).ToList();

        // The space key is the trigger shortcut. A focused button would also take it as
        // a click and trigger twice.
        _triggerButton.focusable = false;

        SetTempo(_bpm, _beats);
        _triggerButton.clicked += OnTriggerClicked;
        _bpmSlider.RegisterValueChangedCallback(OnBpmChanged);
        _lengthDropdown.RegisterValueChangedCallback(OnLengthChanged);
        BindSourceDropdown();
        BindStyleDropdown();
    }

    void UnbindUI()
    {
        if (_screen != null)
        {
            _screen.UnregisterCallback<ClickEvent>(OnScreenClick);
            _triggerButton.clicked -= OnTriggerClicked;
            _bpmSlider.UnregisterValueChangedCallback(OnBpmChanged);
            _lengthDropdown.UnregisterValueChangedCallback(OnLengthChanged);
        }
        _screen = null;
        _triggerButton = null;
        _bpmSlider = null;
        _lengthDropdown = null;
        if (_sourceDropdown != null)
            _sourceDropdown.UnregisterValueChangedCallback(OnSourceDropdownChanged);
        _sourceDropdown = null;
        if (_styleDropdown != null)
            _styleDropdown.UnregisterValueChangedCallback(OnStyleDropdownChanged);
        _styleDropdown = null;
    }

    void BindSourceDropdown()
    {
        if (_sourceDropdown == null) return;

        _sourceDropdown.UnregisterValueChangedCallback(OnSourceDropdownChanged);
        _sourceDropdown.choices = new List<string>(_sourceChoices);
        _sourceDropdown.SetEnabled(_sourceChoices.Count > 0);
        SetSelectedSource(_selectedSourceIndex);
        _sourceDropdown.RegisterValueChangedCallback(OnSourceDropdownChanged);
    }

    void BindStyleDropdown()
    {
        if (_styleDropdown == null || _styleChoices.Count == 0) return;

        _styleDropdown.UnregisterValueChangedCallback(OnStyleDropdownChanged);
        _styleDropdown.choices = new List<string>(_styleChoices);
        _styleDropdown.SetValueWithoutNotify(_styleChoices[_selectedStyleIndex]);
        _styleDropdown.RegisterValueChangedCallback(OnStyleDropdownChanged);
    }

    void OnSourceDropdownChanged(ChangeEvent<string> change)
    {
        _selectedSourceIndex = _sourceDropdown.index;
        SourceSelectionChanged?.Invoke(_selectedSourceIndex);
    }

    void OnStyleDropdownChanged(ChangeEvent<string> change)
    {
        _selectedStyleIndex = _styleDropdown.index;
        StyleSelectionChanged?.Invoke(_selectedStyleIndex);
    }

    void OnTriggerClicked() => TriggerRequested?.Invoke();

    void OnBpmChanged(ChangeEvent<int> change)
    {
        _bpm = change.newValue;
        TempoChanged?.Invoke(_bpm, _beats);
    }

    void OnLengthChanged(ChangeEvent<string> change)
    {
        _beats = LengthChoices[_lengthDropdown.index];
        TempoChanged?.Invoke(_bpm, _beats);
    }
}

} // namespace VideoProcessing
