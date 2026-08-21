import type { TransducerConfig } from './transducerConfig';
import { bandpassFIR, hilbertEnvelope } from './helper';
import { getClassicalFocalGridM, getElementPositionM, transducerConfig } from './transducerConfig';
import type { TxRxRfStore } from './txRxRfStore';

export type BeamformerType = 'das' | 'gcf' | 'sa-das';
export type ReceiveApodizationWindow = 'none' | 'hanning';

export type BeamformingOptions = {
    samplingFreqHz: number;
    speedOfSoundMps?: number;
    elementPitchM?: number;
    dynamicRangeDb?: number;
    tgcSlope?: number;
    transducerConfig?: TransducerConfig;
    receiveApodizationWindow?: ReceiveApodizationWindow;
    receiveFNumber?: number;
    /** Time-zero offset in samples (MATLAB meta.t0 * fs). Applied inside delay indexing. */
    timeZeroOffsetSamples?: number;
    /** When false, skip Hanning/F-number apodization (matches apodization_enabled=false). */
    apodizationEnabled?: boolean;
};

/** Linear envelope image (post-DAS/GCF, pre-log display). */
export type ClassicalBeamformResult = {
    image: number[][];
    lateralXMm: number[];
};

/** Log-compress linear B-mode for display (matches wulpus_show_bmode.m). Input: depth x lateral. */
export function bmodeLinearToDisplayDb(imageDepthByLateral: number[][], dynamicRangeDb: number): number[][] {
    let maxVal = 0;
    for (const row of imageDepthByLateral) {
        for (const v of row) {
            const absV = Math.abs(v);
            if (absV > maxVal) maxVal = absV;
        }
    }
    if (maxVal <= 0) return imageDepthByLateral.map((row) => row.map(() => -dynamicRangeDb));

    const floorDb = -Math.max(1, dynamicRangeDb);
    return imageDepthByLateral.map((row) =>
        row.map((v) => {
            const norm = Math.max(Math.abs(v) / maxVal, 1e-8);
            const db = 20 * Math.log10(norm);
            return Math.max(db, floorDb);
        })
    );
}

type PreparedChannel = {
    data: number[];
    channelId: number;
    xM: number;
    yM: number;
};

function linearInterpolate(arr: number[], idx: number): number {
    if (idx <= 0) return arr[0] ?? 0;
    const maxIdx = arr.length - 1;
    if (idx >= maxIdx) return arr[maxIdx] ?? 0;
    const i0 = Math.floor(idx);
    const frac = idx - i0;
    return (arr[i0] ?? 0) * (1 - frac) + (arr[i0 + 1] ?? 0) * frac;
}

/** Linear interpolation; returns 0 outside [0, length-1] (MATLAB interp1 ..., 0). */
function linearInterpolateZero(arr: number[], idx: number): number {
    if (arr.length === 0 || idx < 0 || idx > arr.length - 1) return 0;
    return linearInterpolate(arr, idx);
}

function prepareClassicalChannels(rfByChannel: number[][], cfg?: TransducerConfig): PreparedChannel[] {
    const indices = cfg?.activeRxElementIndices.length
        ? cfg.activeRxElementIndices
        : rfByChannel.map((_, i) => i);

    const prepared: PreparedChannel[] = [];
    for (const channelId of indices) {
        if (channelId < 0 || channelId >= rfByChannel.length) continue;
        let data = rfByChannel[channelId]?.slice() ?? [];
        if (data.length === 0) continue;

        if (cfg?.preprocessing.filter.enabled) {
            data = bandpassFIR(
                data,
                cfg.samplingFreqHz,
                cfg.preprocessing.filter.lowCutHz,
                cfg.preprocessing.filter.highCutHz,
                Math.max(11, cfg.preprocessing.filter.order * 16 + 1)
            );
        }

        if (cfg && cfg.preprocessing.prepadZerosSamples > 0) {
            const zeros = new Array<number>(cfg.preprocessing.prepadZerosSamples).fill(0);
            data = zeros.concat(data);
        }

        const { xM, yM } = getElementPositionM(channelId);
        prepared.push({ data, channelId, xM, yM });
    }

    return prepared;
}

/**
 * RX apodization for element positions (matches wulpus_compute_apod_weights.m).
 * xPos and returned weights are parallel arrays indexed 0..n-1.
 */
export function computeApodWeightsForElements(
    xPos: number[],
    xFocus: number,
    z: number,
    fNumber: number,
    window: ReceiveApodizationWindow,
    pitchM: number
): number[] {
    const n = xPos.length;
    const weights = new Array<number>(n).fill(0);
    if (z <= 0) return weights;

    let halfAperture = (fNumber > 0) ? z / (2 * fNumber) : Number.POSITIVE_INFINITY;
    if (fNumber > 0 && pitchM > 0) {
        halfAperture = Math.max(halfAperture, 1.5 * pitchM);
    }

    const active: { idx: number; x: number }[] = [];
    for (let i = 0; i < n; i++) {
        if (Math.abs(xPos[i] - xFocus) <= halfAperture) active.push({ idx: i, x: xPos[i] });
    }
    if (active.length === 0) {
        for (let i = 0; i < n; i++) active.push({ idx: i, x: xPos[i] });
    }
    active.sort((a, b) => a.x - b.x);

    for (let k = 0; k < active.length; k++) {
        const idx = active[k].idx;
        let w = 1;
        if (window === 'hanning' && active.length > 1) {
            w = 0.5 - 0.5 * Math.cos((2 * Math.PI * k) / (active.length - 1));
        }
        weights[idx] = w;
    }
    return weights;
}

function computeApertureWeights(
    channels: PreparedChannel[],
    xLine: number,
    z: number,
    fNumber: number,
    window: ReceiveApodizationWindow
): number[] {
    const n = channels.length;
    if (n === 0) return [];
    const pitchM = transducerConfig.pitchM;
    const xPos = channels.map((ch) => ch.xM);
    return computeApodWeightsForElements(xPos, xLine, z, fNumber, window, pitchM);
}

function receivePathM(xLine: number, xM: number, yM: number, z: number): number {
    const dRx = Math.sqrt((xLine - xM) ** 2 + yM ** 2 + z ** 2);
    return z + dRx;
}

type BeamformCoreOptions = {
    fs: number;
    c: number;
    tgcSlope: number;
    apodWindow: ReceiveApodizationWindow;
    receiveFNumber: number;
    mode: BeamformerType;
};

function classicalBeamformCore(
    channels: PreparedChannel[],
    focalXM: number[],
    options: BeamformCoreOptions
): ClassicalBeamformResult {
    if (channels.length === 0 || focalXM.length === 0) {
        return { image: [[]], lateralXMm: [] };
    }

    const { fs, c, tgcSlope, apodWindow, receiveFNumber, mode } = options;
    const nSamples = Math.max(...channels.map((ch) => ch.data.length));
    const envByChannel = channels.map((ch) => hilbertEnvelope(ch.data, 61));

    const nLines = focalXM.length;
    const image = Array.from({ length: nLines }, () => new Array<number>(nSamples).fill(0));

    for (let line = 0; line < nLines; line++) {
        const xLine = focalXM[line];
        for (let s = 0; s < nSamples; s++) {
            const z = ((s / fs) * c) / 2;
            const depthNorm = nSamples > 1 ? s / (nSamples - 1) : 0;
            const tgc = 1 + tgcSlope * depthNorm;
            const apodWeights = computeApertureWeights(channels, xLine, z, receiveFNumber, apodWindow);

            const rfVals: number[] = [];
            let dasAcc = 0;
            let weightSum = 0;

            for (let ch = 0; ch < channels.length; ch++) {
                if (apodWeights[ch] <= 0) continue;
                const { xM, yM } = channels[ch];
                const totalDist = receivePathM(xLine, xM, yM, z);
                const refDist = 2 * z;
                const delaySamples = ((totalDist - refDist) / c) * fs;
                const delayedIdx = s + delaySamples;

                const env = linearInterpolate(envByChannel[ch], delayedIdx) * tgc;
                dasAcc += apodWeights[ch] * env;
                weightSum += apodWeights[ch];

                if (mode === 'gcf') {
                    const rf = linearInterpolate(channels[ch].data, delayedIdx) * tgc;
                    rfVals.push(rf);
                }
            }

            const dasVal = weightSum > 0 ? dasAcc / weightSum : 0;
            if (mode === 'das') {
                image[line][s] = dasVal;
                continue;
            }

            if (rfVals.length === 0) {
                image[line][s] = 0;
                continue;
            }
            const sumRf = rfVals.reduce((a, b) => a + b, 0);
            const sumSq = rfVals.reduce((a, b) => a + b * b, 0);
            const gcf = Math.max(0, Math.min(1, (sumRf * sumRf) / (rfVals.length * sumSq + 1e-12)));
            image[line][s] = dasVal * gcf;
        }
    }

    const lateralXMm = focalXM.map((x) => x * 1e3);
    return { image, lateralXMm };
}

function resolveBeamformOptions(options: BeamformingOptions): BeamformCoreOptions & { cfg?: TransducerConfig } {
    const cfg = options.transducerConfig;
    return {
        cfg,
        fs: cfg?.samplingFreqHz ?? options.samplingFreqHz,
        c: cfg?.soundSpeedMps ?? options.speedOfSoundMps ?? 1540,
        tgcSlope: options.tgcSlope ?? cfg?.beamforming.tgcSlope ?? 1.5,
        apodWindow: options.receiveApodizationWindow ?? cfg?.beamforming.receiveApodizationWindow ?? 'none',
        receiveFNumber: options.receiveFNumber ?? cfg?.beamforming.receiveFNumber ?? 1.7,
        mode: 'das',
    };
}

/**
 * Classical B-mode using delay-and-sum receive beamforming on a 2×4 element layout.
 * Output is beamformed on a dense lateral grid (default 256 lines, full aperture span).
 */
export function delayAndSumBeamform(rfByChannel: number[][], options: BeamformingOptions): ClassicalBeamformResult {
    const channels = prepareClassicalChannels(rfByChannel, options.transducerConfig);
    const cfg = options.transducerConfig;
    const nLines = cfg?.beamforming.classicalLateralLines ?? 256;
    const focalXM = getClassicalFocalGridM(nLines, cfg?.pitchM);
    const coreOpts = resolveBeamformOptions(options);
    return classicalBeamformCore(channels, focalXM, { ...coreOpts, mode: 'das' });
}

export function gcfBeamform(rfByChannel: number[][], options: BeamformingOptions): ClassicalBeamformResult {
    const channels = prepareClassicalChannels(rfByChannel, options.transducerConfig);
    const cfg = options.transducerConfig;
    const nLines = cfg?.beamforming.classicalLateralLines ?? 256;
    const focalXM = getClassicalFocalGridM(nLines, cfg?.pitchM);
    const coreOpts = resolveBeamformOptions(options);
    return classicalBeamformCore(channels, focalXM, { ...coreOpts, mode: 'gcf' });
}

function preprocessTrace(raw: number[], cfg: TransducerConfig): number[] {
    let data = raw.slice();
    if (data.length === 0) return data;
    if (cfg.preprocessing.filter.enabled) {
        data = bandpassFIR(
            data,
            cfg.samplingFreqHz,
            cfg.preprocessing.filter.lowCutHz,
            cfg.preprocessing.filter.highCutHz,
            Math.max(11, cfg.preprocessing.filter.order * 16 + 1)
        );
    }
    if (cfg.preprocessing.prepadZerosSamples > 0) {
        data = new Array<number>(cfg.preprocessing.prepadZerosSamples).fill(0).concat(data);
    }
    return data;
}

/**
 * Spherical synthetic-aperture DAS (matches manual_das_sa.m).
 * Input store: rf[tx][rx] traces; output image[lateral][depth].
 */
export function saDasBeamform(store: TxRxRfStore, options: BeamformingOptions): ClassicalBeamformResult {
    const cfg = options.transducerConfig ?? transducerConfig;
    const fs = cfg.samplingFreqHz ?? options.samplingFreqHz;
    const c = cfg.soundSpeedMps ?? options.speedOfSoundMps ?? 1540;
    const pitchM = cfg.pitchM;
    const nElements = store.numElements;
    const apodWindow = options.receiveApodizationWindow ?? cfg.beamforming.receiveApodizationWindow ?? 'hanning';
    const fNumber = options.receiveFNumber ?? cfg.beamforming.receiveFNumber ?? 1.7;
    const useApod = options.apodizationEnabled !== false;
    const t0Samples = options.timeZeroOffsetSamples ?? cfg.beamforming.timeZeroOffsetSamples ?? 0;

    const xPos: number[] = [];
    const yPos: number[] = [];
    for (let i = 0; i < nElements; i++) {
        const { xM, yM } = getElementPositionM(i);
        xPos.push(xM);
        yPos.push(yM);
    }

    let nSamples = 0;
    const envByTxRx: number[][][] = Array.from({ length: nElements }, () =>
        Array.from({ length: nElements }, () => [] as number[])
    );

    for (let it = 0; it < nElements; it++) {
        for (let ir = 0; ir < nElements; ir++) {
            if (!store.coverage[it][ir]) continue;
            const raw = store.rf[it][ir];
            if (!raw?.length) continue;
            const prepped = preprocessTrace(raw, cfg);
            envByTxRx[it][ir] = hilbertEnvelope(prepped, 61);
            nSamples = Math.max(nSamples, envByTxRx[it][ir].length);
        }
    }

    if (nSamples === 0) {
        return { image: [[]], lateralXMm: [] };
    }

    const nLines = cfg.beamforming.classicalLateralLines ?? 256;
    const focalXM = getClassicalFocalGridM(nLines, pitchM);
    const image = Array.from({ length: nLines }, () => new Array<number>(nSamples).fill(0));

    for (let line = 0; line < nLines; line++) {
        const x = focalXM[line];
        for (let iz = 0; iz < nSamples; iz++) {
            const z = ((iz / fs) * c) / 2;
            if (z <= 0) continue;

            const apodRx = useApod
                ? computeApodWeightsForElements(xPos, x, z, fNumber, apodWindow, pitchM)
                : new Array<number>(nElements).fill(1);

            let acc = 0;
            let wsum = 0;

            for (let it = 0; it < nElements; it++) {
                for (let ir = 0; ir < nElements; ir++) {
                    const trace = envByTxRx[it][ir];
                    if (!trace.length) continue;

                    let w = 1;
                    if (useApod) {
                        w = apodRx[ir];
                        if (w <= 0) continue;
                    }

                    const dTx = Math.sqrt((x - xPos[it]) ** 2 + yPos[it] ** 2 + z ** 2);
                    const dRx = Math.sqrt((x - xPos[ir]) ** 2 + yPos[ir] ** 2 + z ** 2);
                    const tau = (dTx + dRx) / c;
                    const idx = tau * fs - t0Samples;
                    const s = linearInterpolateZero(trace, idx);
                    acc += w * s;
                    wsum += w;
                }
            }

            image[line][iz] = wsum > 0 ? acc / wsum : 0;
        }
    }

    const lateralXMm = focalXM.map((xm) => xm * 1e3);
    return { image, lateralXMm };
}

export const BEAMFORMERS: Record<Exclude<BeamformerType, 'sa-das'>, (rfByChannel: number[][], options: BeamformingOptions) => ClassicalBeamformResult> = {
    das: delayAndSumBeamform,
    gcf: gcfBeamform,
};
