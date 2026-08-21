import type { BeamformerType } from './beamforming';

export type FilterHint = {
    enabled: boolean;
    order: number;
    lowCutHz: number;
    highCutHz: number;
};

export type PreprocessingHints = {
    frameAverageRange?: [number, number];
    channelPermutation1Based?: number[];
    prepadZerosSamples: number;
    filter: FilterHint;
};

export type ReceiveApodizationWindow = 'none' | 'hanning';

export type ElementPositionM = { xM: number; yM: number };

export type TransducerConfig = {
    name: string;
    arrayType: 'linear';
    numElements: number;
    activeRxElementIndices: number[];
    samplingFreqHz: number;
    soundSpeedMps: number;
    centerFreqHz: number;
    pitchM: number;
    rowSpacingM: number;
    elementWidthM: number;
    elementHeightM: number;
    initialTimeS: number;
    preprocessing: PreprocessingHints;
    beamforming: {
        defaultBeamformer: BeamformerType;
        supportedBeamformers: BeamformerType[];
        dynamicRangeDb: number;
        classicalLateralLines: number;
        tgcSlope: number;
        timeZeroOffsetSamples: number;
        receiveApodizationWindow: ReceiveApodizationWindow;
        receiveFNumber: number;
    };
};

const PITCH_M = 520e-6;
const ROW_SPACING_M = PITCH_M / 2;

/** Physical 2×4 layout: top row 3-2-1-0, bottom row 4-5-6-7 (left to right). */
function buildElementPositionByChannel(): Record<number, ElementPositionM> {
    const topRow = [3, 2, 1, 0];
    const bottomRow = [4, 5, 6, 7];
    const xFactors = [-1.5, -0.5, 0.5, 1.5];
    const positions: Record<number, ElementPositionM> = {};
    for (let col = 0; col < 4; col++) {
        const xM = xFactors[col] * PITCH_M;
        positions[topRow[col]] = { xM, yM: ROW_SPACING_M / 2 };
        positions[bottomRow[col]] = { xM, yM: -ROW_SPACING_M / 2 };
    }
    return positions;
}

export const elementPositionByChannel = buildElementPositionByChannel();

export function getElementPositionM(channelId: number): ElementPositionM {
    return elementPositionByChannel[channelId] ?? { xM: 0, yM: 0 };
}

/** Evenly spaced focal x positions over full 2×4 aperture (matches MATLAB linspace). */
export function getClassicalFocalGridM(nLines: number = 256, pitchM: number = PITCH_M): number[] {
    if (nLines < 1) return [];
    const xMin = -1.5 * pitchM;
    const xMax = 1.5 * pitchM;
    if (nLines === 1) return [(xMin + xMax) / 2];
    const step = (xMax - xMin) / (nLines - 1);
    return Array.from({ length: nLines }, (_, i) => xMin + i * step);
}

/**
 * Parameters adapted from wulpus_pro_bf.m.
 * The probe is 16 elements, but the frontend currently operates on 8 active channels.
 */
export const transducerConfig: TransducerConfig = {
    name: 'polyCMUT_IPA',
    arrayType: 'linear',
    numElements: 16,
    activeRxElementIndices: [0, 1, 2, 3, 4, 5, 6, 7],
    samplingFreqHz: 8e6,
    soundSpeedMps: 1170,
    centerFreqHz: 2e6,
    pitchM: PITCH_M,
    rowSpacingM: ROW_SPACING_M,
    elementWidthM: 0,
    elementHeightM: 8469e-6,
    initialTimeS: 0,
    preprocessing: {
        frameAverageRange: [3, 25],
        channelPermutation1Based: [4, 7, 3, 8, 2, 6, 1, 5, 16, 12, 15, 11, 14, 9, 13, 10],
        prepadZerosSamples: 8 * 16,
        filter: {
            enabled: true,
            order: 4,
            lowCutHz: 1.6e6,
            highCutHz: 3.3e6,
        },
    },
    beamforming: {
        defaultBeamformer: 'das',
        supportedBeamformers: ['das', 'gcf', 'sa-das'],
        dynamicRangeDb: 40,
        classicalLateralLines: 256,
        tgcSlope: 1.5,
        timeZeroOffsetSamples: 0,
        receiveApodizationWindow: 'hanning',
        receiveFNumber: 1.7,
    },
};
