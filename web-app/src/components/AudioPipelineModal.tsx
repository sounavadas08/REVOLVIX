import { Radio, SlidersHorizontal, Sparkles, X } from 'lucide-react';
import type { AudioPipelineSettings, AudioQualityPref, EqPresetId } from '../types';
import { EQ_LABELS, EQ_PRESETS } from '../utils/audioEngine';

interface AudioPipelineModalProps {
  settings: AudioPipelineSettings;
  dspActiveForCurrent: boolean;
  onChange: (next: AudioPipelineSettings) => void;
  onClose: () => void;
}

export function AudioPipelineModal({
  settings,
  dspActiveForCurrent,
  onChange,
  onClose,
}: AudioPipelineModalProps) {
  const applyPreset = (preset: EqPresetId) => {
    const p = EQ_PRESETS[preset];
    onChange({
      ...settings,
      eqEnabled: true,
      eqPreset: preset,
      bands: [...p.bands] as [number, number, number, number, number],
      bassBoost: p.bassBoost,
    });
  };

  const setBand = (index: number, value: number) => {
    const bands = [...settings.bands] as [number, number, number, number, number];
    bands[index] = value;
    onChange({ ...settings, eqEnabled: true, eqPreset: 'flat', bands });
  };

  const toggle = (key: 'eqEnabled' | 'spatialAudio' | 'dynamics' | 'skipSilence' | 'songRadioAutoplay') =>
    onChange({ ...settings, [key]: !settings[key] });

  return (
    <div className="fixed inset-0 z-[75] flex items-center justify-center p-4 bg-black/65">
      <div className="rx-glass w-full max-w-2xl max-h-[90vh] overflow-y-auto rounded-3xl p-6 space-y-5">
        <div className="flex items-center justify-between gap-3">
          <div className="flex items-center gap-2.5">
            <SlidersHorizontal size={20} style={{ color: 'var(--rx-accent)' }} />
            <div>
              <h2 className="text-lg font-bold leading-tight">Audio Pipeline &amp; Equalizer</h2>
              <p className="text-xs" style={{ color: 'var(--rx-muted)' }}>
                {dspActiveForCurrent
                  ? 'Live Web Audio DSP active for current local/bundled track'
                  : 'DSP applies to local & bundled tracks (external streams bypass to avoid CORS silence)'}
              </p>
            </div>
          </div>
          <button
            onClick={onClose}
            className="p-2 rounded-full hover:bg-white/10 cursor-pointer"
            style={{ color: 'var(--rx-muted)' }}
            aria-label="Close Audio Pipeline"
          >
            <X size={18} />
          </button>
        </div>

        {/* Presets */}
        <div className="space-y-2">
          <div className="flex items-center justify-between">
            <span className="text-xs font-semibold uppercase tracking-wider" style={{ color: 'var(--rx-muted)' }}>
              5-Band Equalizer
            </span>
            <button
              onClick={() => toggle('eqEnabled')}
              className="text-xs font-semibold px-3 py-1 rounded-full cursor-pointer"
              style={{
                background: settings.eqEnabled ? 'var(--rx-accent)' : 'var(--rx-card)',
                color: settings.eqEnabled ? 'var(--rx-accent-ink)' : 'var(--rx-muted)',
                border: '1px solid var(--rx-rim-soft)',
              }}
            >
              {settings.eqEnabled ? 'EQ On' : 'EQ Bypassed'}
            </button>
          </div>
          <div className="flex flex-wrap gap-1.5">
            {(Object.keys(EQ_PRESETS) as EqPresetId[]).map((id) => {
              const active = settings.eqEnabled && settings.eqPreset === id;
              return (
                <button
                  key={id}
                  onClick={() => applyPreset(id)}
                  className="px-3 py-1.5 rounded-xl text-xs font-semibold cursor-pointer transition-colors"
                  style={{
                    background: active ? 'rgba(104, 220, 146, 0.2)' : 'var(--rx-card)',
                    color: active ? 'var(--rx-accent)' : 'var(--rx-text)',
                    border: active ? '1px solid var(--rx-accent)' : '1px solid var(--rx-rim-soft)',
                  }}
                >
                  {EQ_PRESETS[id].label}
                </button>
              );
            })}
          </div>
        </div>

        {/* Band sliders */}
        <div
          className="grid grid-cols-5 gap-3 p-4 rounded-2xl"
          style={{
            background: 'var(--rx-card)',
            border: '1px solid var(--rx-rim-soft)',
            opacity: settings.eqEnabled ? 1 : 0.55,
          }}
        >
          {EQ_LABELS.map((label, i) => (
            <div key={label} className="flex flex-col items-center gap-2">
              <span className="text-[11px] tabular-nums font-semibold" style={{ color: 'var(--rx-accent)' }}>
                {settings.bands[i] > 0 ? `+${settings.bands[i]}` : settings.bands[i]} dB
              </span>
              <input
                type="range"
                min={-12}
                max={12}
                step={1}
                value={settings.bands[i]}
                onChange={(e) => setBand(i, Number(e.target.value))}
                aria-label={`${label} gain`}
                className="rx-slider w-full"
                style={{
                  accentColor: 'var(--rx-accent)',
                  background: `linear-gradient(to right, var(--rx-track-bg) 0%, var(--rx-accent) ${
                    ((settings.bands[i] + 12) / 24) * 100
                  }%, var(--rx-track-bg) 100%)`,
                }}
              />
              <span className="text-[10px]" style={{ color: 'var(--rx-muted)' }}>
                {label}
              </span>
            </div>
          ))}
        </div>

        {/* Analog Bass + Crossfade */}
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <div
            className="p-4 rounded-2xl space-y-2"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
          >
            <div className="flex items-center justify-between text-xs font-semibold">
              <span>Analog Bass Boost</span>
              <span style={{ color: 'var(--rx-accent)' }}>+{settings.bassBoost} dB</span>
            </div>
            <input
              type="range"
              min={0}
              max={10}
              step={1}
              value={settings.bassBoost}
              onChange={(e) => onChange({ ...settings, bassBoost: Number(e.target.value) })}
              className="rx-slider w-full"
              style={{
                background: `linear-gradient(to right, var(--rx-accent) 0%, var(--rx-accent) ${
                  settings.bassBoost * 10
                }%, var(--rx-track-bg) ${settings.bassBoost * 10}%, var(--rx-track-bg) 100%)`,
              }}
            />
          </div>

          <div
            className="p-4 rounded-2xl space-y-2"
            style={{ background: 'var(--rx-card)', border: '1px solid var(--rx-rim-soft)' }}
          >
            <div className="flex items-center justify-between text-xs font-semibold">
              <span>AutoMix Crossfade</span>
              <span style={{ color: 'var(--rx-accent)' }}>
                {settings.crossfadeSec === 0 ? 'Off' : `${settings.crossfadeSec}s`}
              </span>
            </div>
            <input
              type="range"
              min={0}
              max={8}
              step={1}
              value={settings.crossfadeSec}
              onChange={(e) => onChange({ ...settings, crossfadeSec: Number(e.target.value) })}
              className="rx-slider w-full"
              style={{
                background: `linear-gradient(to right, var(--rx-accent) 0%, var(--rx-accent) ${
                  (settings.crossfadeSec / 8) * 100
                }%, var(--rx-track-bg) ${(settings.crossfadeSec / 8) * 100}%, var(--rx-track-bg) 100%)`,
              }}
            />
          </div>
        </div>

        {/* Toggles */}
        <div
          className="rounded-2xl divide-y"
          style={{
            background: 'var(--rx-card)',
            border: '1px solid var(--rx-rim-soft)',
          }}
        >
          {(
            [
              {
                key: 'spatialAudio',
                title: 'Spatial Audio',
                subtitle: 'Widens stereo image with subtle Haas delay bus.',
              },
              {
                key: 'dynamics',
                title: 'HDR Dynamics Compressor',
                subtitle: 'Balances loud peaks and quiet passages.',
              },
              {
                key: 'skipSilence',
                title: 'Skip Silence',
                subtitle: 'Advances smoothly past quiet gaps longer than 1.2s (local/bundled).',
              },
              {
                key: 'songRadioAutoplay',
                title: 'Song Radio Autoplay',
                subtitle: 'Auto-queues related tracks when the current queue ends.',
                icon: Radio,
              },
            ] as const
          ).map(({ key, title, subtitle }) => (
            <div
              key={key}
              className="flex items-center justify-between gap-4 px-4 py-3"
              style={{ borderColor: 'var(--rx-rim-soft)' }}
            >
              <div>
                <div className="text-sm font-semibold flex items-center gap-1.5">
                  {key === 'songRadioAutoplay' && (
                    <Radio size={14} style={{ color: 'var(--rx-accent)' }} />
                  )}
                  {title}
                </div>
                <div className="text-xs" style={{ color: 'var(--rx-muted)' }}>
                  {subtitle}
                </div>
              </div>
              <button
                role="switch"
                aria-checked={settings[key]}
                data-checked={settings[key]}
                onClick={() => toggle(key)}
                className="rx-toggle"
                style={{
                  background: settings[key] ? 'var(--rx-accent)' : 'var(--rx-elevated)',
                }}
              >
                <span className="rx-toggle-thumb" />
              </button>
            </div>
          ))}
        </div>

        {/* Audio Quality Pref */}
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-2 text-xs font-semibold" style={{ color: 'var(--rx-muted)' }}>
            <Sparkles size={14} style={{ color: 'var(--rx-accent)' }} />
            Preferred streaming quality
          </div>
          <div className="flex gap-1.5">
            {(
              [
                ['lossless', 'Lossless'],
                ['high', 'High'],
                ['saver', 'Data Saver'],
              ] as Array<[AudioQualityPref, string]>
            ).map(([id, label]) => (
              <button
                key={id}
                onClick={() => onChange({ ...settings, audioQuality: id })}
                className="px-3 py-1.5 rounded-full text-xs font-semibold cursor-pointer"
                style={{
                  background: settings.audioQuality === id ? 'var(--rx-accent)' : 'var(--rx-card)',
                  color: settings.audioQuality === id ? 'var(--rx-accent-ink)' : 'var(--rx-muted)',
                  border: '1px solid var(--rx-rim-soft)',
                }}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}
