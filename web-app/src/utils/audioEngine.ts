import type { AudioPipelineSettings, EqPresetId } from '../types';

export const EQ_FREQUENCIES = [60, 230, 910, 3600, 14000] as const;

export const EQ_LABELS = ['60 Hz', '230 Hz', '910 Hz', '3.6 kHz', '14 kHz'] as const;

export const EQ_PRESETS: Record<
  EqPresetId,
  { label: string; bands: [number, number, number, number, number]; bassBoost: number }
> = {
  flat: { label: 'Flat', bands: [0, 0, 0, 0, 0], bassBoost: 0 },
  bass: { label: 'Analog Bass', bands: [6, 4, 0, -1, 1], bassBoost: 5 },
  vocal: { label: 'Vocal', bands: [-2, 1, 5, 4, 1], bassBoost: 0 },
  electronic: { label: 'Electronic', bands: [5, 2, -1, 3, 5], bassBoost: 3 },
  warm: { label: 'Warm', bands: [3, 2, 1, -1, -2], bassBoost: 2 },
  acoustic: { label: 'Acoustic', bands: [2, 1, 2, 3, 2], bassBoost: 1 },
};

export const DEFAULT_PIPELINE: AudioPipelineSettings = {
  eqEnabled: true,
  eqPreset: 'flat',
  bands: [0, 0, 0, 0, 0],
  bassBoost: 0,
  spatialAudio: false,
  dynamics: true,
  skipSilence: false,
  crossfadeSec: 0,
  songRadioAutoplay: true,
  audioQuality: 'high',
};

/**
 * Web Audio DSP chain attached strictly to the local/same-origin <audio> element
 * so third-party non-CORS streams never go silent.
 */
export class AudioEngine {
  private ctx: AudioContext | null = null;
  private source: MediaElementAudioSourceNode | null = null;
  private filters: BiquadFilterNode[] = [];
  private bassShelf: BiquadFilterNode | null = null;
  private compressor: DynamicsCompressorNode | null = null;
  private stereoDelayL: DelayNode | null = null;
  private stereoDelayR: DelayNode | null = null;
  private spatialWetGain: GainNode | null = null;
  private spatialDryGain: GainNode | null = null;
  private analyser: AnalyserNode | null = null;
  private sampleBuf: Uint8Array<ArrayBuffer> | null = null;
  private element: HTMLAudioElement | null = null;
  private attached = false;

  attach(el: HTMLAudioElement): boolean {
    if (this.attached && this.element === el) return true;
    try {
      const Ctx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
      if (!Ctx) return false;
      this.ctx = new Ctx();
      this.element = el;
      this.source = this.ctx.createMediaElementSource(el);

      // 5-band EQ
      this.filters = EQ_FREQUENCIES.map((freq, idx) => {
        const f = this.ctx!.createBiquadFilter();
        f.type = idx === 0 ? 'lowshelf' : idx === EQ_FREQUENCIES.length - 1 ? 'highshelf' : 'peaking';
        f.frequency.value = freq;
        f.Q.value = 1.1;
        f.gain.value = 0;
        return f;
      });

      this.bassShelf = this.ctx.createBiquadFilter();
      this.bassShelf.type = 'lowshelf';
      this.bassShelf.frequency.value = 95;
      this.bassShelf.gain.value = 0;

      // Subtle Haas-based stereo widening bus for Spatial Audio
      const splitter = this.ctx.createChannelSplitter(2);
      const merger = this.ctx.createChannelMerger(2);
      this.stereoDelayL = this.ctx.createDelay(0.05);
      this.stereoDelayR = this.ctx.createDelay(0.05);
      this.stereoDelayL.delayTime.value = 0.008;
      this.stereoDelayR.delayTime.value = 0.017;
      this.spatialDryGain = this.ctx.createGain();
      this.spatialWetGain = this.ctx.createGain();
      this.spatialDryGain.gain.value = 1;
      this.spatialWetGain.gain.value = 0;

      this.compressor = this.ctx.createDynamicsCompressor();
      this.compressor.threshold.value = -16;
      this.compressor.knee.value = 22;
      this.compressor.ratio.value = 3;
      this.compressor.attack.value = 0.005;
      this.compressor.release.value = 0.18;

      this.analyser = this.ctx.createAnalyser();
      this.analyser.fftSize = 512;
      this.sampleBuf = new Uint8Array(new ArrayBuffer(this.analyser.frequencyBinCount));

      // Connect: source -> filters -> bassShelf -> dry/wet spatial -> compressor -> analyser -> dest
      let node: AudioNode = this.source;
      for (const f of this.filters) {
        node.connect(f);
        node = f;
      }
      node.connect(this.bassShelf);

      // Dry path
      this.bassShelf.connect(this.spatialDryGain);
      this.spatialDryGain.connect(this.compressor);

      // Wet spatial widening path
      this.bassShelf.connect(splitter);
      splitter.connect(this.stereoDelayL, 0);
      splitter.connect(this.stereoDelayR, 1);
      this.stereoDelayL.connect(merger, 0, 1);
      this.stereoDelayR.connect(merger, 0, 0);
      merger.connect(this.spatialWetGain);
      this.spatialWetGain.connect(this.compressor);

      this.compressor.connect(this.analyser);
      this.analyser.connect(this.ctx.destination);
      this.attached = true;
      return true;
    } catch {
      return false;
    }
  }

  async resume(): Promise<void> {
    if (this.ctx && this.ctx.state === 'suspended') {
      try {
        await this.ctx.resume();
      } catch {
        // Autoplay policies may defer until next gesture.
      }
    }
  }

  apply(settings: AudioPipelineSettings): void {
    if (!this.attached || !this.ctx) return;
    const now = this.ctx.currentTime;
    this.filters.forEach((f, idx) => {
      const target = settings.eqEnabled ? settings.bands[idx] : 0;
      f.gain.setTargetAtTime(target, now, 0.03);
    });
    if (this.bassShelf) {
      const boost = settings.eqEnabled ? settings.bassBoost : 0;
      this.bassShelf.gain.setTargetAtTime(boost, now, 0.03);
    }
    if (this.spatialWetGain && this.spatialDryGain) {
      this.spatialWetGain.gain.setTargetAtTime(settings.spatialAudio ? 0.34 : 0, now, 0.05);
      this.spatialDryGain.gain.setTargetAtTime(settings.spatialAudio ? 0.86 : 1, now, 0.05);
    }
    if (this.compressor) {
      this.compressor.ratio.setTargetAtTime(settings.dynamics ? 3 : 1, now, 0.05);
    }
  }

  /** Returns normalized RMS level (0..1) of the currently playing local/builtin audio. */
  getRmsLevel(): number {
    if (!this.analyser || !this.sampleBuf) return 1;
    this.analyser.getByteTimeDomainData(this.sampleBuf);
    let sum = 0;
    for (let i = 0; i < this.sampleBuf.length; i++) {
      const v = (this.sampleBuf[i] - 128) / 128;
      sum += v * v;
    }
    return Math.sqrt(sum / this.sampleBuf.length);
  }
}
