import { LOCAL_KEY } from "./App";
import type { WulpusConfig } from "./websocket-types";


export const getDefaultConfig = (): WulpusConfig => {
  return {
    tx_rx_config: [{ config_id: 0, tx_channels: [0], rx_channels: [0], optimized_switching: true }],
    us_config: {
      num_acqs: 500,
      dcdc_turnon: 100,
      meas_period: 321965,
      trans_freq: 2250000,
      pulse_freq: 2250000,
      num_pulses: 1,
      sampling_freq: 8000000,
      num_samples: 400,
      rx_gain: 3.5,
      num_txrx_configs: 1,
      tx_configs: [0],
      rx_configs: [1],
      start_hvmuxrx: 500,
      start_ppg: 500,
      turnon_adc: 5,
      start_pgainbias: 5,
      start_adcsampl: 503,
      restart_capt: 3000,
      capt_timeout: 3000,
    }
  }
}

export const getInitialConfig = () => {
  let defaultConfig: WulpusConfig = getDefaultConfig();
  const raw = localStorage.getItem(LOCAL_KEY);
  if (raw) {
    const parsed = JSON.parse(raw) as Partial<WulpusConfig>;
    if (parsed && typeof parsed === 'object' && parsed.tx_rx_config && parsed.us_config) {
      defaultConfig = parsed as WulpusConfig;
    }
  }
  return defaultConfig;
};


// Helper DSP utilities
function sinc(x: number) {
  if (x === 0) return 1;
  const pix = Math.PI * x;
  return Math.sin(pix) / pix;
}

function hammingWindow(n: number) {
  const ALPHA = 0.54;
  const BETA = 0.46;
  const out = new Array<number>(n);

  for (let i = 0; i < n; i++) {
    out[i] = ALPHA - BETA * Math.cos((2 * Math.PI * i) / (n - 1));
  }
  return out;
}

export function bandpassFIR(data: number[], fs: number, lowHz: number, highHz: number, nTaps = 101) {
  // design windowed-sinc bandpass (linear-phase FIR)
  if (nTaps % 2 === 0) nTaps += 1; // make odd
  const mid = (nTaps - 1) / 2;
  const low = lowHz / fs; // normalized (0..0.5)
  const high = highHz / fs;
  const win = hammingWindow(nTaps);
  const h: number[] = new Array(nTaps);
  for (let n = 0; n <= (nTaps - 1); n++) {
    const k = n - mid;
    // ideal bandpass = high * sinc(2*high*k) - low * sinc(2*low*k)
    h[n] = 2 * high * sinc(2 * high * k) - 2 * low * sinc(2 * low * k);
    h[n] *= win[n];
  }
  // apply forward-backward filtering to approximate filtfilt (zero-phase)
  const tmp = new Array<number>(data.length).fill(0);
  for (let i = 0; i < data.length; i++) {
    let acc = 0;
    for (let k = 0; k < nTaps; k++) {
      const idx = i - (nTaps - 1 - k);
      if (idx >= 0 && idx < data.length) acc += h[k] * data[idx];
    }
    tmp[i] = acc;
  }

  // reverse, filter again, then reverse to get zero-phase effect
  const revIn = tmp.slice().reverse();
  const tmp2 = new Array<number>(data.length).fill(0);
  for (let i = 0; i < revIn.length; i++) {
    let acc = 0;
    for (let k = 0; k < nTaps; k++) {
      const idx = i - (nTaps - 1 - k);
      if (idx >= 0 && idx < revIn.length) acc += h[k] * revIn[idx];
    }
    tmp2[i] = acc;
  }
  return tmp2.reverse();
}

/** Hann-windowed sinusoid spanning approximately numPulses cycles (ideal TX pulse). */
export function idealPulse(fs: number, pulseFreq: number, numPulses: number): number[] {
  if (fs <= 0 || pulseFreq <= 0 || numPulses <= 0) return [1];
  let n = Math.max(3, Math.round(numPulses * fs / pulseFreq));
  if (n % 2 === 0) n += 1;
  const pulse = new Array<number>(n);
  let energy = 0;
  for (let i = 0; i < n; i++) {
    const t = i / fs;
    const hann = 0.5 * (1 - Math.cos((2 * Math.PI * i) / (n - 1)));
    pulse[i] = Math.sin(2 * Math.PI * pulseFreq * t) * hann;
    energy += pulse[i] * pulse[i];
  }
  const norm = Math.sqrt(energy);
  if (norm > 0) {
    for (let i = 0; i < n; i++) pulse[i] /= norm;
  }
  return pulse;
}

/** Direct matched filter: correlate RF with the ideal TX pulse (mode "same"). */
export function matchedFilterIdealPulse(
  data: number[],
  fs: number,
  pulseFreq: number,
  numPulses: number,
): number[] {
  const pulse = idealPulse(fs, pulseFreq, numPulses);
  const n = data.length;
  const m = pulse.length;
  const out = new Array<number>(n).fill(0);
  // Correlate with pulse: out[i] = sum_k data[i+k] * pulse[k], centered like numpy mode="same"
  const half = Math.floor((m - 1) / 2);
  for (let i = 0; i < n; i++) {
    let acc = 0;
    for (let k = 0; k < m; k++) {
      const idx = i - half + k;
      if (idx >= 0 && idx < n) acc += data[idx] * pulse[k];
    }
    out[i] = acc;
  }
  return out;
}

export function hilbertEnvelope(data: number[], nTaps = 101) {
  // approximate analytic signal via FIR Hilbert transformer
  if (nTaps % 2 === 0) nTaps += 1; // ensure odd
  const mid = (nTaps - 1) / 2;
  const win = hammingWindow(nTaps);
  const h: number[] = new Array(nTaps).fill(0);
  for (let n = 0; n < nTaps; n++) {
    const k = n - mid;
    if (k === 0) {
      h[n] = 0;
    } else if (k % 2 === 0) {
      h[n] = 0;
    } else {
      h[n] = 2 / (Math.PI * k);
    }
    h[n] *= win[n];
  }
  // compute imaginary part (convolution)
  const imag = new Array<number>(data.length).fill(0);
  for (let i = 0; i < data.length; i++) {
    let acc = 0;
    for (let k = 0; k < nTaps; k++) {
      const idx = i - (nTaps - 1 - k);
      if (idx >= 0 && idx < data.length) acc += h[k] * data[idx];
    }
    imag[i] = acc;
  }
  // envelope sqrt(real^2 + imag^2)
  const out = new Array<number>(data.length);
  for (let i = 0; i < data.length; i++) {
    out[i] = Math.hypot(data[i], imag[i]);
  }
  return out;
}

function nextPow2(n: number): number {
  let p = 1;
  while (p < n) p <<= 1;
  return p;
}

/** In-place radix-2 Cooley–Tukey FFT on interleaved [re0, im0, re1, im1, ...]. Length must be power of 2. */
function fftRadix2(re: number[], im: number[]): void {
  const n = re.length;
  // bit reversal
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) {
      const tr = re[i]; re[i] = re[j]; re[j] = tr;
      const ti = im[i]; im[i] = im[j]; im[j] = ti;
    }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const ang = (-2 * Math.PI) / len;
    const wlenRe = Math.cos(ang);
    const wlenIm = Math.sin(ang);
    for (let i = 0; i < n; i += len) {
      let wRe = 1;
      let wIm = 0;
      for (let j = 0; j < len / 2; j++) {
        const uRe = re[i + j];
        const uIm = im[i + j];
        const vRe = re[i + j + len / 2] * wRe - im[i + j + len / 2] * wIm;
        const vIm = re[i + j + len / 2] * wIm + im[i + j + len / 2] * wRe;
        re[i + j] = uRe + vRe;
        im[i + j] = uIm + vIm;
        re[i + j + len / 2] = uRe - vRe;
        im[i + j + len / 2] = uIm - vIm;
        const nextWRe = wRe * wlenRe - wIm * wlenIm;
        wIm = wRe * wlenIm + wIm * wlenRe;
        wRe = nextWRe;
      }
    }
  }
}

/**
 * One-sided magnitude spectrum in dB.
 * Hann window + zero-pad to next power of 2, then rFFT magnitudes.
 */
export function magnitudeSpectrumDb(
  data: number[],
  fs: number,
): { fHz: number[]; magDb: number[] } {
  const fHz: number[] = [];
  const magDb: number[] = [];
  if (!data.length || fs <= 0) return { fHz, magDb };

  const n0 = data.length;
  const n = nextPow2(n0);
  const re = new Array<number>(n).fill(0);
  const im = new Array<number>(n).fill(0);
  // Hann window on original samples, then zero-pad
  for (let i = 0; i < n0; i++) {
    const hann = 0.5 * (1 - Math.cos((2 * Math.PI * i) / (n0 - 1 || 1)));
    re[i] = data[i] * hann;
  }
  fftRadix2(re, im);

  const half = Math.floor(n / 2);
  const eps = 1e-12;
  // Scale so DC/Nyquist are not double-counted oddly; use 2/n0 for one-sided (except DC/Nyquist)
  for (let k = 0; k <= half; k++) {
    const mag = Math.hypot(re[k], im[k]) / n0;
    const oneSided = k === 0 || k === half ? mag : 2 * mag;
    fHz.push((k * fs) / n);
    magDb.push(20 * Math.log10(oneSided + eps));
  }
  return { fHz, magDb };
}

export async function toggleFullscreen(plotContainerRef: React.RefObject<HTMLDivElement | null>) {
  const el = plotContainerRef.current;
  if (!el) return;
  if (!document.fullscreenElement) {
    const elWithVendors = el as HTMLElement & {
      webkitRequestFullscreen?: () => Promise<void> | void;
      msRequestFullscreen?: () => Promise<void> | void;
    };
    if (elWithVendors.requestFullscreen) await elWithVendors.requestFullscreen();
    else if (elWithVendors.webkitRequestFullscreen) await elWithVendors.webkitRequestFullscreen();
    else if (elWithVendors.msRequestFullscreen) await elWithVendors.msRequestFullscreen();
  } else {
    const docWithVendors = document as Document & {
      webkitExitFullscreen?: () => Promise<void> | void;
      msExitFullscreen?: () => Promise<void> | void;
    };
    if (document.exitFullscreen) await document.exitFullscreen();
    else if (docWithVendors.webkitExitFullscreen) await docWithVendors.webkitExitFullscreen();
    else if (docWithVendors.msExitFullscreen) await docWithVendors.msExitFullscreen();
  }
}