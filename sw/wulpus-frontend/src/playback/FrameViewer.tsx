import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type Plotly from "plotly.js";
import type { PlotMouseEvent, PlotSelectionEvent } from "plotly.js";
import Plot from "react-plotly.js";
import RangeSlider from "react-range-slider-input";
import { toast } from "react-hot-toast";
import type {
    RecordingFrame,
    RecordingInfo,
    TrackFilterMethod,
    TrackMethod,
    TrackSignalSource,
} from "../api";
import {
    GATE_INTERFACE_ROLES,
    getRecordingFrame,
    listRecordingGateMethods,
    loadRecordingCheckpoints,
    loadRecordingGates,
    saveRecordingCheckpoints,
    saveRecordingGates,
    trackRecordingPeak,
} from "../api";
import { bandpassFIR, hilbertEnvelope, matchedFilterIdealPulse } from "../helper";
import { transducerConfig } from "../transducerConfig";
import {
    applyTubeSmoothing,
    computeTubeMetrics,
    formatDeltaMm,
    formatMm,
    normalizeSmoothWindow,
    type TubeSmoothMethod,
} from "./tubeMetrics";

type FrameViewerProps = {
    filename: string | null;
    info: RecordingInfo | null;
};

type GateId = 0 | 1 | 2 | 3;

type GateState = {
    enabled: boolean;
    seedStart: number;
    seedEnd: number;
    searchRadius: number;
    minSample: number;
    maxSample: number | null;
    signalSource: TrackSignalSource;
    peaks: (number | null)[] | null;
    scores: (number | null)[] | null;
    scoresP2p: (number | null)[] | null;
    scoresProminence: (number | null)[] | null;
    scoresGateSnr: (number | null)[] | null;
    manuallyAdjusted: boolean;
    seedFrame: number;
};

type GateColors = {
    name: string;
    line: string;
    fill: string;
    fillSeed: string;
    border: string;
    chip: string;
    chipActive: string;
};

const GATE_IDS: GateId[] = [0, 1, 2, 3];

const GATE_COLORS: GateColors[] = [
    {
        name: "Gate 1",
        line: "#16a34a",
        fill: "rgba(34, 197, 94, 0.15)",
        fillSeed: "rgba(34, 197, 94, 0.12)",
        border: "rgba(34, 197, 94, 0.45)",
        chip: "border-green-500 text-green-800",
        chipActive: "bg-green-100 ring-2 ring-green-500",
    },
    {
        name: "Gate 2",
        line: "#2563eb",
        fill: "rgba(37, 99, 235, 0.15)",
        fillSeed: "rgba(37, 99, 235, 0.12)",
        border: "rgba(37, 99, 235, 0.45)",
        chip: "border-blue-500 text-blue-800",
        chipActive: "bg-blue-100 ring-2 ring-blue-500",
    },
    {
        name: "Gate 3",
        line: "#9333ea",
        fill: "rgba(147, 51, 234, 0.15)",
        fillSeed: "rgba(147, 51, 234, 0.12)",
        border: "rgba(147, 51, 234, 0.45)",
        chip: "border-purple-500 text-purple-800",
        chipActive: "bg-purple-100 ring-2 ring-purple-500",
    },
    {
        name: "Gate 4",
        line: "#ea580c",
        fill: "rgba(234, 88, 12, 0.15)",
        fillSeed: "rgba(234, 88, 12, 0.12)",
        border: "rgba(234, 88, 12, 0.45)",
        chip: "border-orange-500 text-orange-800",
        chipActive: "bg-orange-100 ring-2 ring-orange-500",
    },
];

const COAST_FILL = "rgba(234, 179, 8, 0.18)";
const COAST_BORDER = "rgba(202, 138, 4, 0.55)";
const COAST_LINE = "#ca8a04";

const CHECKPOINT_COLORS = {
    start: "#059669",
    mid: "#dc2626",
    end: "#7c3aed",
} as const;

function formatTimestampUs(timestampUs: number): string {
    const date = new Date(timestampUs / 1000);
    if (Number.isNaN(date.getTime())) return String(timestampUs);
    const pad = (n: number, w = 2) => String(n).padStart(w, "0");
    return (
        `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
        `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}.` +
        `${pad(date.getMilliseconds(), 3)}`
    );
}

function makeDefaultGate(enabled: boolean, numSamples: number): GateState {
    const last = Math.max(0, numSamples - 1);
    return {
        enabled,
        seedStart: 0,
        seedEnd: last,
        searchRadius: 30,
        minSample: 0,
        maxSample: numSamples > 0 ? last : null,
        signalSource: "envelope",
        peaks: null,
        scores: null,
        scoresP2p: null,
        scoresProminence: null,
        scoresGateSnr: null,
        manuallyAdjusted: false,
        seedFrame: 0,
    };
}

function makeDefaultGates(numSamples: number): GateState[] {
    return GATE_IDS.map((id) => makeDefaultGate(id === 0, numSamples));
}

function coastDisplaySample(
    peaks: (number | null)[] | null,
    frameIndex: number,
): number | null {
    if (!peaks) return null;
    if (peaks[frameIndex] !== null && peaks[frameIndex] !== undefined) {
        return peaks[frameIndex];
    }
    for (let i = frameIndex - 1; i >= 0; i--) {
        if (peaks[i] !== null && peaks[i] !== undefined) return peaks[i];
    }
    for (let i = frameIndex + 1; i < peaks.length; i++) {
        if (peaks[i] !== null && peaks[i] !== undefined) return peaks[i];
    }
    return null;
}

function scoreSeriesFromRows(
    rows: Array<Record<string, unknown>>,
    role: string,
    metric: string,
    count: number,
): (number | null)[] | null {
    const values: (number | null)[] = Array(count).fill(null);
    rows.forEach((row, rowIndex) => {
        const frame = Number(row.frame_index ?? row.frame ?? row.index ?? rowIndex);
        if (!Number.isInteger(frame) || frame < 0 || frame >= count) return;
        const v = row[`${role}_${metric}`];
        values[frame] = typeof v === "number" ? v : null;
    });
    return values.some((value) => value !== null) ? values : null;
}

function effectiveMax(gate: GateState, numSamples: number): number {
    return gate.maxSample ?? Math.max(0, numSamples - 1);
}

function sourceLabel(source: TrackSignalSource): string {
    if (source === "raw") return "raw RF";
    if (source === "filtered") return "filtered RF";
    return "envelope";
}

export function FrameViewer({ filename, info }: FrameViewerProps) {
    const [frameIndex, setFrameIndex] = useState(0);
    const [frame, setFrame] = useState<RecordingFrame | null>(null);
    const [loading, setLoading] = useState(false);
    const [error, setError] = useState<string | null>(null);
    const fetchGen = useRef(0);

    const [selectedTxRxId, setSelectedTxRxId] = useState<number | null>(null);
    const [channelGates, setChannelGates] = useState<Record<string, GateState[]>>({});
    const [activeGateId, setActiveGateId] = useState<GateId>(0);
    const [tracking, setTracking] = useState(false);
    const [trackError, setTrackError] = useState<string | null>(null);
    const [savingGates, setSavingGates] = useState(false);
    const [loadMethodChoices, setLoadMethodChoices] = useState<TrackMethod[] | null>(null);
    const [savingCheckpoints, setSavingCheckpoints] = useState(false);
    const [startFrame, setStartFrame] = useState<number | null>(null);
    const [midFrame, setMidFrame] = useState<number | null>(null);
    const [endFrame, setEndFrame] = useState<number | null>(null);
    const [volumeMl, setVolumeMl] = useState<string>("");
    const [angleDeg, setAngleDeg] = useState<string>("");
    const [repeat, setRepeat] = useState<string>("");
    const [tubePosition, setTubePosition] = useState<"" | "center" | "end_A" | "end_B">("");
    const [checkpointNotes, setCheckpointNotes] = useState("");

    const samplingFreq = info?.config.us_config.sampling_freq ?? 8_000_000;
    const sampleToDepthMm = useCallback(
        (sample: number) =>
            ((sample / samplingFreq) * transducerConfig.soundSpeedMps / 2) * 1e3,
        [samplingFreq],
    );
    const minLowCutHz = useCallback((fs: number) => (fs / 2) * 0.1, []);
    const maxHighCutHz = useCallback((fs: number) => (fs / 2) * 0.9, []);
    const [lowCutHz, setLowCutHz] = useState(minLowCutHz(samplingFreq));
    const [highCutHz, setHighCutHz] = useState(maxHighCutHz(samplingFreq));
    const [filterMethod, setFilterMethod] = useState<TrackFilterMethod>("bandpass");
    const [trackMethod, setTrackMethod] = useState<TrackMethod>("peak");
    const [matchedPulseFreqHz, setMatchedPulseFreqHz] = useState(2_250_000);
    const [matchedNumPulses, setMatchedNumPulses] = useState(1);
    const [tubeSmoothMethod, setTubeSmoothMethod] = useState<TubeSmoothMethod>("none");
    const [tubeSmoothWindow, setTubeSmoothWindow] = useState(5);

    const txRxIds = useMemo(() => {
        const ids = info?.tx_rx_ids?.filter(Number.isFinite) ?? [];
        return ids.length ? ids : [0];
    }, [info]);
    const channelFrameCount =
        info?.channel_frame_counts?.[String(selectedTxRxId)] ?? info?.frame_count ?? 0;
    const maxIndex = Math.max(0, channelFrameCount - 1);
    const numSamples = info?.num_samples ?? 0;
    const gates = channelGates[String(selectedTxRxId)] ?? makeDefaultGates(numSamples);

    const activeGate = gates[activeGateId];
    const activeTracked = activeGate.peaks !== null;
    const activeTrackedSample = activeGate.peaks ? activeGate.peaks[frameIndex] : null;
    const activeDisplaySample = useMemo(
        () => coastDisplaySample(activeGate.peaks, frameIndex),
        [activeGate.peaks, frameIndex],
    );
    const activeLostHere = activeTracked && activeTrackedSample === null;
    const activeEffectiveMax = effectiveMax(activeGate, numSamples);
    const anyTrackedVisible = gates.some((g) => g.enabled && g.peaks !== null);

    const updateChannelGate = useCallback(
        (txRxId: number, id: GateId, patch: Partial<GateState>) => {
            setChannelGates((prev) => {
                const existing = prev[String(txRxId)] ?? makeDefaultGates(numSamples);
                const editedSeed = [
                    "seedStart",
                    "seedEnd",
                    "searchRadius",
                    "minSample",
                    "maxSample",
                    "signalSource",
                ].some((key) => key in patch);
                return {
                    ...prev,
                    [String(txRxId)]: existing.map((gate, index) =>
                        index === id
                            ? {
                                  ...gate,
                                  ...patch,
                                  ...(editedSeed ? { manuallyAdjusted: true } : {}),
                              }
                            : gate,
                    ),
                };
            });
        },
        [numSamples],
    );
    const updateGate = useCallback(
        (id: GateId, patch: Partial<GateState>) => {
            if (selectedTxRxId !== null) updateChannelGate(selectedTxRxId, id, patch);
        },
        [selectedTxRxId, updateChannelGate],
    );

    useEffect(() => {
        setLowCutHz(minLowCutHz(samplingFreq));
        setHighCutHz(maxHighCutHz(samplingFreq));
    }, [samplingFreq, minLowCutHz, maxHighCutHz]);

    useEffect(() => {
        setFrameIndex(0);
        setFrame(null);
        setError(null);
        setTrackError(null);
        setActiveGateId(0);
        setFilterMethod("bandpass");
        setMatchedPulseFreqHz(info?.config.us_config.pulse_freq ?? 2_250_000);
        setMatchedNumPulses(Math.max(1, info?.config.us_config.num_pulses ?? 1));
        const channelIds = info?.tx_rx_ids?.filter(Number.isFinite) ?? [];
        const ids = channelIds.length ? channelIds : [0];
        setSelectedTxRxId(ids[0]);
        setChannelGates(
            Object.fromEntries(ids.map((id) => [String(id), makeDefaultGates(info?.num_samples ?? 0)])),
        );
        setStartFrame(null);
        setMidFrame(null);
        setEndFrame(null);
        setVolumeMl("");
        setAngleDeg("");
        setRepeat("");
        setCheckpointNotes("");
        fetchGen.current += 1;
    }, [filename, info]);

    useEffect(() => {
        if (!filename || !info || selectedTxRxId === null || channelFrameCount === 0) return;

        const index = Math.min(Math.max(0, frameIndex), maxIndex);
        if (index !== frameIndex) {
            setFrameIndex(index);
            return;
        }

        const gen = ++fetchGen.current;
        setLoading(true);
        setError(null);

        getRecordingFrame(filename, index, selectedTxRxId)
            .then((data) => {
                if (gen !== fetchGen.current) return;
                setFrame(data);
            })
            .catch((e) => {
                if (gen !== fetchGen.current) return;
                setError(String(e));
            })
            .finally(() => {
                if (gen === fetchGen.current) setLoading(false);
            });
    }, [filename, info, frameIndex, maxIndex, selectedTxRxId, channelFrameCount]);

    const raw = frame?.samples ?? [];
    const sampleX = useMemo(() => raw.map((_, i) => i), [raw]);
    const filteredFrame = useMemo(() => {
        if (!raw.length) return [];
        if (filterMethod === "matched") {
            return matchedFilterIdealPulse(raw, samplingFreq, matchedPulseFreqHz, matchedNumPulses);
        }
        return bandpassFIR(raw, samplingFreq, lowCutHz, highCutHz, 31);
    }, [raw, samplingFreq, lowCutHz, highCutHz, filterMethod, matchedPulseFreqHz, matchedNumPulses]);
    const envelopeFrame = useMemo(
        () => (filteredFrame.length ? hilbertEnvelope(filteredFrame, 101) : []),
        [filteredFrame],
    );

    const rfShapes = useMemo(() => {
        const shapes: Partial<Plotly.Shape>[] = [];

        // Gray ignore zones for the active gate's min/max
        if (activeGate.minSample > 0 && numSamples > 0) {
            shapes.push({
                type: "rect",
                xref: "x",
                yref: "paper",
                x0: 0,
                x1: Math.min(activeGate.minSample, numSamples - 1),
                y0: 0,
                y1: 1,
                fillcolor: "rgba(107, 114, 128, 0.18)",
                line: { width: 0 },
                layer: "below",
            });
        }
        if (activeEffectiveMax < numSamples - 1 && numSamples > 0) {
            shapes.push({
                type: "rect",
                xref: "x",
                yref: "paper",
                x0: activeEffectiveMax,
                x1: numSamples - 1,
                y0: 0,
                y1: 1,
                fillcolor: "rgba(107, 114, 128, 0.18)",
                line: { width: 0 },
                layer: "below",
            });
        }

        for (const id of GATE_IDS) {
            const gate = gates[id];
            if (!gate.enabled) continue;
            const colors = GATE_COLORS[id];
            const effMax = effectiveMax(gate, numSamples);
            const isTracked = gate.peaks !== null;
            const trackedAtFrame = gate.peaks ? gate.peaks[frameIndex] : null;
            const display = coastDisplaySample(gate.peaks, frameIndex);
            const lost = isTracked && trackedAtFrame === null;

            if (isTracked && display !== null) {
                const gateLo = Math.max(gate.minSample, display - gate.searchRadius);
                const gateHi = Math.min(effMax, display + gate.searchRadius);
                if (gateLo <= gateHi) {
                    shapes.push({
                        type: "rect",
                        xref: "x",
                        yref: "paper",
                        x0: gateLo,
                        x1: gateHi,
                        y0: 0,
                        y1: 1,
                        fillcolor: lost ? COAST_FILL : colors.fill,
                        line: {
                            width: id === activeGateId ? 1.5 : 1,
                            color: lost ? COAST_BORDER : colors.border,
                        },
                        layer: "below",
                    });
                }
                shapes.push({
                    type: "line",
                    xref: "x",
                    yref: "paper",
                    x0: display,
                    x1: display,
                    y0: 0,
                    y1: 1,
                    line: {
                        color: lost ? COAST_LINE : colors.line,
                        width: id === activeGateId ? 2.5 : 2,
                        dash: "dot",
                    },
                    layer: "above",
                });
            } else {
                const lo = Math.max(gate.minSample, Math.min(gate.seedStart, gate.seedEnd));
                const hi = Math.min(effMax, Math.max(gate.seedStart, gate.seedEnd));
                if (numSamples > 0 && hi > lo) {
                    shapes.push({
                        type: "rect",
                        xref: "x",
                        yref: "paper",
                        x0: lo,
                        x1: hi,
                        y0: 0,
                        y1: 1,
                        fillcolor: colors.fillSeed,
                        line: {
                            width: id === activeGateId ? 1.5 : 0,
                            color: colors.border,
                        },
                        layer: "below",
                    });
                }
            }
        }

        return shapes;
    }, [gates, activeGateId, activeGate.minSample, activeEffectiveMax, numSamples, frameIndex]);

    const depthTraces = useMemo(() => {
        const traces: Plotly.Data[] = [];
        for (const id of GATE_IDS) {
            const gate = gates[id];
            if (!gate.enabled || !gate.peaks) continue;
            const colors = GATE_COLORS[id];
            const x: number[] = [];
            const y: number[] = [];
            gate.peaks.forEach((p, i) => {
                if (p !== null) {
                    x.push(i);
                    y.push(sampleToDepthMm(p));
                }
            });
            if (x.length === 0) continue;
            traces.push({
                x,
                y,
                type: "scatter",
                mode: "lines",
                line: { color: colors.line, width: 1.5 },
                name: colors.name,
            });
            const display = coastDisplaySample(gate.peaks, frameIndex);
            const lost = gate.peaks[frameIndex] === null;
            if (display !== null) {
                traces.push({
                    x: [frameIndex],
                    y: [sampleToDepthMm(display)],
                    type: "scatter",
                    mode: "markers",
                    marker: {
                        color: lost ? COAST_LINE : colors.line,
                        size: 8,
                    },
                    name: `${colors.name} current`,
                    showlegend: false,
                });
            }
        }
        return traces;
    }, [gates, frameIndex, sampleToDepthMm]);

    const tubeMetricsRaw = useMemo(
        () => computeTubeMetrics(gates, sampleToDepthMm),
        [gates, sampleToDepthMm],
    );

    const tubeMetrics = useMemo(
        () => applyTubeSmoothing(tubeMetricsRaw, tubeSmoothMethod, tubeSmoothWindow),
        [tubeMetricsRaw, tubeSmoothMethod, tubeSmoothWindow],
    );

    const tubeCurrent = useMemo(() => {
        const pt = tubeMetrics.series.find((p) => p.frame === frameIndex) ?? null;
        const b = tubeMetrics.baseline;
        if (!pt || !b) {
            return {
                top: null as number | null,
                id: null as number | null,
                bot: null as number | null,
                dTop: null as number | null,
                dId: null as number | null,
                dBot: null as number | null,
                overall: null as number | null,
                dOverall: null as number | null,
            };
        }
        return {
            top: pt.topThicknessMm,
            id: pt.internalDiameterMm,
            bot: pt.bottomThicknessMm,
            dTop: pt.topThicknessMm - b.topThicknessMm,
            dId: pt.internalDiameterMm - b.internalDiameterMm,
            dBot: pt.bottomThicknessMm - b.bottomThicknessMm,
            overall: pt.overallDiameterMm,
            dOverall: pt.overallDiameterMm - b.overallDiameterMm,
        };
    }, [tubeMetrics, frameIndex]);

    const tubeMetricTraces = useMemo(() => {
        const { series } = tubeMetrics;
        if (series.length === 0) return [] as Plotly.Data[];
        const frames = series.map((p) => p.frame);
        const topY = series.map((p) => p.topThicknessMm);
        const idY = series.map((p) => p.internalDiameterMm);
        const botY = series.map((p) => p.bottomThicknessMm);
        const overallY = series.map((p) => p.overallDiameterMm);
        const traces: Plotly.Data[] = [
            {
                x: frames,
                y: topY,
                type: "scatter",
                mode: "lines",
                name: "Top thickness",
                line: { color: GATE_COLORS[0].line, width: 1.5 },
            },
            {
                x: frames,
                y: idY,
                type: "scatter",
                mode: "lines",
                name: "Internal diameter",
                line: { color: "#0f766e", width: 1.5 },
            },
            {
                x: frames,
                y: botY,
                type: "scatter",
                mode: "lines",
                name: "Bottom thickness",
                line: { color: GATE_COLORS[3].line, width: 1.5 },
            },
            {
                x: frames,
                y: overallY,
                type: "scatter",
                mode: "lines",
                name: "Overall diameter",
                line: { color: "#334155", width: 1.5 },
            },
        ];
        const cur = series.find((p) => p.frame === frameIndex);
        if (cur) {
            traces.push(
                {
                    x: [frameIndex],
                    y: [cur.topThicknessMm],
                    type: "scatter",
                    mode: "markers",
                    marker: { color: GATE_COLORS[0].line, size: 8 },
                    showlegend: false,
                    name: "Top current",
                },
                {
                    x: [frameIndex],
                    y: [cur.internalDiameterMm],
                    type: "scatter",
                    mode: "markers",
                    marker: { color: "#0f766e", size: 8 },
                    showlegend: false,
                    name: "ID current",
                },
                {
                    x: [frameIndex],
                    y: [cur.bottomThicknessMm],
                    type: "scatter",
                    mode: "markers",
                    marker: { color: GATE_COLORS[3].line, size: 8 },
                    showlegend: false,
                    name: "Bottom current",
                },
                {
                    x: [frameIndex],
                    y: [cur.overallDiameterMm],
                    type: "scatter",
                    mode: "markers",
                    marker: { color: "#334155", size: 8 },
                    showlegend: false,
                    name: "Overall current",
                },
            );
        }
        return traces;
    }, [tubeMetrics, frameIndex]);

    const checkpointShapes = useMemo(() => {
        const shapes: Partial<Plotly.Shape>[] = [];
        const entries: Array<{ frame: number | null; color: string; label: string }> = [
            { frame: startFrame, color: CHECKPOINT_COLORS.start, label: "start" },
            { frame: midFrame, color: CHECKPOINT_COLORS.mid, label: "mid" },
            { frame: endFrame, color: CHECKPOINT_COLORS.end, label: "end" },
        ];
        for (const entry of entries) {
            if (entry.frame === null) continue;
            shapes.push({
                type: "line",
                xref: "x",
                yref: "paper",
                x0: entry.frame,
                x1: entry.frame,
                y0: 0,
                y1: 1,
                line: { color: entry.color, width: 2, dash: "dot" },
                layer: "above",
            });
        }
        return shapes;
    }, [startFrame, midFrame, endFrame]);

    function handleScrub(value: string) {
        setFrameIndex(Number(value));
    }

    function applySeedRange(a: number, b: number) {
        if (activeGate.peaks !== null) return;
        const lo = Math.max(0, Math.min(Math.round(a), Math.round(b)));
        const hi = Math.min(
            Math.max(0, numSamples - 1),
            Math.max(Math.round(a), Math.round(b)),
        );
        updateGate(activeGateId, { seedStart: lo, seedEnd: hi });
    }

    function handleSelected(event: Readonly<PlotSelectionEvent>) {
        if (activeGate.peaks !== null) return;
        const range = event.range?.x;
        if (!range || range.length < 2) return;
        applySeedRange(range[0], range[1]);
    }

    function handleClick(event: Readonly<PlotMouseEvent>) {
        if (activeGate.peaks !== null) return;
        const x = event.points?.[0]?.x;
        if (typeof x !== "number") return;
        if (event.event.shiftKey) {
            applySeedRange(x - activeGate.searchRadius, x + activeGate.searchRadius);
        }
    }

    async function trackOneGate(
        id: GateId,
        gate: GateState,
        txRxId: number,
    ): Promise<boolean> {
        if (!filename || !info) return false;
        const effMax = effectiveMax(gate, numSamples);
        if (gate.seedStart === gate.seedEnd && numSamples > 1) {
            throw new Error(
                trackMethod === "xcorr"
                    ? `${GATE_COLORS[id].name}: select a template window (seed range)`
                    : `${GATE_COLORS[id].name}: select a seed sample range`,
            );
        }
        const result = await trackRecordingPeak(filename, {
            seed_frame: frameIndex,
            seed_start: gate.seedStart,
            seed_end: gate.seedEnd,
            search_radius: gate.searchRadius,
            min_sample: gate.minSample,
            max_sample: effMax,
            low_cut_hz: lowCutHz,
            high_cut_hz: highCutHz,
            signal_source: gate.signalSource,
            filter_method: filterMethod,
            track_method: trackMethod,
            tx_rx_id: txRxId,
            ...(filterMethod === "matched"
                ? {
                      pulse_freq: matchedPulseFreqHz,
                      num_pulses: matchedNumPulses,
                  }
                : {}),
        });
        updateChannelGate(txRxId, id, {
            peaks: result.peaks,
            scores: result.scores ?? result.scores_p2p ?? null,
            scoresP2p: result.scores_p2p ?? null,
            scoresProminence: result.scores_prominence ?? null,
            scoresGateSnr: result.scores_gate_snr ?? null,
            seedFrame: result.seed_frame,
            manuallyAdjusted: false,
        });
        return true;
    }

    async function handleTrackSelected() {
        if (!filename || !info) return;
        setTracking(true);
        setTrackError(null);
        try {
            if (selectedTxRxId === null) return;
            await trackOneGate(activeGateId, activeGate, selectedTxRxId);
            toast.success(
                `${GATE_COLORS[activeGateId].name} tracked on ${sourceLabel(activeGate.signalSource)} (${trackMethod === "xcorr" ? "window XC" : "peak"})`,
            );
        } catch (e) {
            const msg = e instanceof Error ? e.message : String(e);
            setTrackError(msg);
            toast.error(`Track failed: ${msg}`);
        } finally {
            setTracking(false);
        }
    }

    async function handleTrackAllEnabled() {
        if (!filename || !info) return;
        const totalEnabled = txRxIds.reduce(
            (total, txRxId) =>
                total + (channelGates[String(txRxId)] ?? []).filter((gate) => gate.enabled).length,
            0,
        );
        if (totalEnabled === 0) {
            toast.error("Enable at least one gate to track");
            return;
        }
        setTracking(true);
        setTrackError(null);
        const results: Array<{ ok: true } | { ok: false; msg: string }> = [];
        for (const txRxId of txRxIds) {
            const snapshot = channelGates[String(txRxId)] ?? makeDefaultGates(numSamples);
            const channelResults = await Promise.all(
                GATE_IDS.filter((id) => snapshot[id].enabled).map(async (id) => {
                    try {
                        await trackOneGate(id, snapshot[id], txRxId);
                        return { ok: true as const };
                    } catch (e) {
                        return { ok: false as const, msg: e instanceof Error ? e.message : String(e) };
                    }
                }),
            );
            results.push(...channelResults);
        }
        const ok = results.filter((r) => r.ok).length;
        const errors = results.flatMap((r) => (r.ok ? [] : [r.msg]));
        if (errors.length) {
            setTrackError(errors.join("; "));
            toast.error(`${ok}/${totalEnabled} gates tracked — ${errors[0]}`);
        } else {
            toast.success(`${ok}/${totalEnabled} gates tracked`);
        }
        setTracking(false);
    }

    function handleClearSelected() {
        updateGate(activeGateId, {
            peaks: null,
            scores: null,
            scoresP2p: null,
            scoresProminence: null,
            scoresGateSnr: null,
        });
        setTrackError(null);
    }

    function handleClearAll() {
        if (selectedTxRxId !== null) {
            setChannelGates((prev) => ({
                ...prev,
                [String(selectedTxRxId)]: (prev[String(selectedTxRxId)] ?? []).map((g) => ({
                    ...g,
                    peaks: null,
                    scores: null,
                    scoresP2p: null,
                    scoresProminence: null,
                    scoresGateSnr: null,
                })),
            }));
        }
        setTrackError(null);
    }

    function handleApplySeedsToAllChannels() {
        if (selectedTxRxId === null) return;
        const source = channelGates[String(selectedTxRxId)] ?? makeDefaultGates(numSamples);
        setChannelGates((prev) =>
            Object.fromEntries(
                txRxIds.map((txRxId) => [
                    String(txRxId),
                    txRxId === selectedTxRxId
                        ? source
                        : source.map((gate, id) => {
                              const target =
                                  prev[String(txRxId)]?.[id] ?? makeDefaultGates(numSamples)[id];
                              return {
                                  ...target,
                                  enabled: gate.enabled,
                                  seedStart: gate.seedStart,
                                  seedEnd: gate.seedEnd,
                                  searchRadius: gate.searchRadius,
                                  minSample: gate.minSample,
                                  maxSample: gate.maxSample,
                                  signalSource: gate.signalSource,
                                  peaks: null,
                                  scores: null,
                                  scoresP2p: null,
                                  scoresProminence: null,
                                  scoresGateSnr: null,
                                  manuallyAdjusted: false,
                              };
                          }),
                ]),
            ),
        );
        toast.success("Seeds copied to all channels");
    }

    async function handleSaveGates() {
        if (!filename) return;
        setSavingGates(true);
        try {
            const activeSource = activeGate?.signalSource ?? "envelope";
            await saveRecordingGates(filename, {
                sampling_freq_hz: samplingFreq,
                sound_speed_mps: transducerConfig.soundSpeedMps,
                track_method: trackMethod,
                filter_method: filterMethod,
                signal_source: activeSource,
                low_cut_hz: lowCutHz,
                high_cut_hz: highCutHz,
                channels: txRxIds.map((txRxId) => ({
                    tx_rx_id: txRxId,
                    interfaces: GATE_INTERFACE_ROLES.map((role, id) => {
                        const gate = (channelGates[String(txRxId)] ?? makeDefaultGates(numSamples))[id];
                        return {
                            role,
                            enabled: gate.enabled,
                            seed_start: gate.seedStart,
                            seed_end: gate.seedEnd,
                            search_radius: gate.searchRadius,
                            min_sample: gate.minSample,
                            max_sample: gate.maxSample,
                            seed_frame: gate.seedFrame,
                            manually_adjusted: gate.manuallyAdjusted,
                            signal_source: gate.signalSource,
                            peaks: gate.peaks,
                            scores: gate.scores,
                            scores_p2p: gate.scoresP2p,
                            scores_prominence: gate.scoresProminence,
                            scores_gate_snr: gate.scoresGateSnr,
                        };
                    }),
                })),
            });
            toast.success("Gates and tracks saved");
        } catch (e) {
            toast.error(`Save failed: ${e instanceof Error ? e.message : String(e)}`);
        } finally {
            setSavingGates(false);
        }
    }

    async function applyLoadedGates(method: TrackMethod) {
        if (!filename) return;
        const loaded = await loadRecordingGates(filename, method);
        setTrackMethod(loaded.gates.track_method);
        setFilterMethod(loaded.gates.filter_method);
        if (loaded.gates.low_cut_hz != null) setLowCutHz(loaded.gates.low_cut_hz);
        if (loaded.gates.high_cut_hz != null) setHighCutHz(loaded.gates.high_cut_hz);
        const next: Record<string, GateState[]> = {};
        for (const txRxId of txRxIds) {
            const channel = loaded.gates.channels.find((item) => item.tx_rx_id === txRxId);
            const defaults = makeDefaultGates(numSamples);
            const rows = loaded.tracks.filter((row) => Number(row.tx_rx_id ?? 0) === txRxId);
            next[String(txRxId)] = GATE_INTERFACE_ROLES.map((role, id) => {
                const saved = channel?.interfaces.find((item) => item.role === role);
                const gate = saved
                    ? {
                          ...defaults[id],
                          enabled: saved.enabled,
                          seedStart: saved.seed_start,
                          seedEnd: saved.seed_end,
                          searchRadius: saved.search_radius,
                          minSample: saved.min_sample,
                          maxSample: saved.max_sample,
                          seedFrame: saved.seed_frame,
                          manuallyAdjusted: saved.manually_adjusted,
                          signalSource: saved.signal_source ?? loaded.gates.signal_source,
                      }
                    : defaults[id];
                if (!rows.length) return gate;
                const count =
                    info?.channel_frame_counts?.[String(txRxId)] ??
                    info?.frame_count ??
                    rows.length;
                const peaks: (number | null)[] = Array(count).fill(null);
                const scores: (number | null)[] = Array(count).fill(null);
                rows.forEach((row, rowIndex) => {
                    const frame = Number(row.frame_index ?? row.frame ?? row.index ?? rowIndex);
                    if (!Number.isInteger(frame) || frame < 0 || frame >= count) return;
                    const sample = row[`${role}_sample`];
                    const score = row[`${role}_score`] ?? row[`${role}_scores`];
                    peaks[frame] = typeof sample === "number" ? sample : null;
                    scores[frame] = typeof score === "number" ? score : null;
                });
                const scoresP2p = scoreSeriesFromRows(rows, role, "p2p", count);
                const scoresProminence = scoreSeriesFromRows(rows, role, "prominence", count);
                const scoresGateSnr = scoreSeriesFromRows(rows, role, "gate_snr", count);
                return {
                    ...gate,
                    peaks: peaks.some((value) => value !== null) ? peaks : null,
                    scores: scores.some((value) => value !== null) ? scores : scoresP2p,
                    scoresP2p,
                    scoresProminence,
                    scoresGateSnr,
                };
            });
        }
        setChannelGates(next);
        toast.success(
            `Gates and tracks loaded (${method === "xcorr" ? "window XC" : "peak"})`,
        );
    }

    async function handleLoadGates() {
        if (!filename) return;
        setSavingGates(true);
        setLoadMethodChoices(null);
        try {
            const { available_methods: methods } = await listRecordingGateMethods(filename);
            if (!methods.length) {
                toast.error("No saved gates found for this recording");
                return;
            }
            if (methods.length === 1) {
                await applyLoadedGates(methods[0]);
                return;
            }
            setLoadMethodChoices(methods);
        } catch (e) {
            toast.error(`Load failed: ${e instanceof Error ? e.message : String(e)}`);
        } finally {
            setSavingGates(false);
        }
    }

    async function handleChooseLoadMethod(method: TrackMethod) {
        setLoadMethodChoices(null);
        setSavingGates(true);
        try {
            await applyLoadedGates(method);
        } catch (e) {
            toast.error(`Load failed: ${e instanceof Error ? e.message : String(e)}`);
        } finally {
            setSavingGates(false);
        }
    }

    function parseOptionalNumber(raw: string): number | null {
        const trimmed = raw.trim();
        if (!trimmed) return null;
        const value = Number(trimmed);
        return Number.isFinite(value) ? value : null;
    }

    async function handleSaveCheckpoints() {
        if (!filename) return;
        if (startFrame === null || midFrame === null || endFrame === null) {
            toast.error("Set start, mid, and end frames before saving");
            return;
        }
        const parsedVolume = parseOptionalNumber(volumeMl);
        const parsedAngle = parseOptionalNumber(angleDeg);
        const parsedRepeat = parseOptionalNumber(repeat);
        if (volumeMl.trim() && parsedVolume === null) {
            toast.error("volume_ml must be a number");
            return;
        }
        if (angleDeg.trim() && parsedAngle === null) {
            toast.error("angle_deg must be a number");
            return;
        }
        if (repeat.trim() && (parsedRepeat === null || !Number.isInteger(parsedRepeat))) {
            toast.error("repeat must be an integer");
            return;
        }
        setSavingCheckpoints(true);
        try {
            await saveRecordingCheckpoints(filename, {
                start_frame: startFrame,
                mid_frame: midFrame,
                end_frame: endFrame,
                volume_ml: parsedVolume,
                angle_deg: parsedAngle,
                repeat: parsedRepeat === null ? null : Math.trunc(parsedRepeat),
                tube_position: tubePosition === "" ? null : tubePosition,
                notes: checkpointNotes,
            });
            toast.success("Checkpoints saved");
        } catch (e) {
            toast.error(`Checkpoint save failed: ${e instanceof Error ? e.message : String(e)}`);
        } finally {
            setSavingCheckpoints(false);
        }
    }

    async function handleLoadCheckpoints() {
        if (!filename) return;
        setSavingCheckpoints(true);
        try {
            const loaded = await loadRecordingCheckpoints(filename);
            const cp = loaded.checkpoints;
            setStartFrame(Number(cp.start_frame));
            setMidFrame(Number(cp.mid_frame));
            setEndFrame(Number(cp.end_frame));
            setVolumeMl(cp.volume_ml == null ? "" : String(cp.volume_ml));
            setAngleDeg(cp.angle_deg == null ? "" : String(cp.angle_deg));
            setRepeat(cp.repeat == null ? "" : String(cp.repeat));
            const pos = cp.tube_position;
            setTubePosition(
                pos === "center" || pos === "end_A" || pos === "end_B" ? pos : "",
            );
            setCheckpointNotes(cp.notes ?? "");
            toast.success("Checkpoints loaded");
        } catch (e) {
            toast.error(`Checkpoint load failed: ${e instanceof Error ? e.message : String(e)}`);
        } finally {
            setSavingCheckpoints(false);
        }
    }

    if (!filename || !info) {
        return (
            <div className="text-gray-500 text-sm">
                Load a recording to scrub and plot RF frames.
            </div>
        );
    }

    if (channelFrameCount === 0) {
        return <div className="text-gray-500 text-sm">This recording has no frames.</div>;
    }

    const gateLabel =
        activeTracked && activeDisplaySample !== null
            ? `${Math.max(activeGate.minSample, activeDisplaySample - activeGate.searchRadius)}–${Math.min(activeEffectiveMax, activeDisplaySample + activeGate.searchRadius)}${activeLostHere ? " (coasting)" : ""}`
            : `${Math.max(activeGate.minSample, Math.min(activeGate.seedStart, activeGate.seedEnd))}–${Math.min(activeEffectiveMax, Math.max(activeGate.seedStart, activeGate.seedEnd))}`;

    return (
        <div className="space-y-4">
            {loadMethodChoices && (
                <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
                    <div className="w-full max-w-sm rounded-lg bg-white p-4 shadow-lg space-y-3">
                        <h3 className="font-medium text-sm">Load which gate method?</h3>
                        <p className="text-xs text-gray-600">
                            Both peak detection and window XC sidecars were found for this recording.
                        </p>
                        <div className="flex flex-wrap gap-2">
                            {loadMethodChoices.includes("peak") && (
                                <button
                                    type="button"
                                    className="bg-blue-600 hover:bg-blue-700 text-white rounded px-3 py-1.5 text-sm"
                                    onClick={() => void handleChooseLoadMethod("peak")}
                                >
                                    Peak detection
                                </button>
                            )}
                            {loadMethodChoices.includes("xcorr") && (
                                <button
                                    type="button"
                                    className="bg-teal-700 hover:bg-teal-800 text-white rounded px-3 py-1.5 text-sm"
                                    onClick={() => void handleChooseLoadMethod("xcorr")}
                                >
                                    Window XC
                                </button>
                            )}
                            <button
                                type="button"
                                className="bg-gray-200 hover:bg-gray-300 text-gray-800 rounded px-3 py-1.5 text-sm"
                                onClick={() => setLoadMethodChoices(null)}
                            >
                                Cancel
                            </button>
                        </div>
                    </div>
                </div>
            )}
            <div className="flex flex-wrap items-center gap-3 text-sm text-gray-700">
                <label className="flex items-center gap-2 shrink-0">
                    <span>Channel</span>
                    <select
                        className="border rounded px-2 py-1 bg-white"
                        value={selectedTxRxId ?? ""}
                        onChange={(e) => {
                            setSelectedTxRxId(Number(e.target.value));
                            setFrameIndex(0);
                            setFrame(null);
                        }}
                    >
                        {txRxIds.map((txRxId) => (
                            <option key={txRxId} value={txRxId}>
                                TX/RX {txRxId}
                            </option>
                        ))}
                    </select>
                </label>
                <label className="flex items-center gap-2 grow min-w-0">
                    <span className="shrink-0">Frame</span>
                    <input
                        type="range"
                        min={0}
                        max={maxIndex}
                        value={frameIndex}
                        onInput={(e) => handleScrub(e.currentTarget.value)}
                        onChange={(e) => handleScrub(e.target.value)}
                        className="grow min-w-32"
                    />
                    <span className="font-mono shrink-0">
                        {frameIndex} / {maxIndex}
                    </span>
                </label>
                {loading && <span className="text-gray-500">Loading…</span>}
            </div>

            {frame && (
                <dl className="grid grid-cols-2 sm:grid-cols-4 gap-2 text-sm">
                    {[
                        ["AQ #", frame.aq_number],
                        ["Timestamp", formatTimestampUs(frame.timestamp_us)],
                        [
                            `${GATE_COLORS[activeGateId].name} sample`,
                            activeTrackedSample ?? (activeLostHere ? "lost (coasting)" : "—"),
                        ],
                        [activeTracked ? "Search gate" : "Seed range", gateLabel],
                    ].map(([label, value]) => (
                        <div key={String(label)} className="rounded border border-gray-200 px-2 py-1.5 min-w-0">
                            <dt className="text-gray-500 text-xs">{label}</dt>
                            <dd className="font-mono text-gray-900 truncate" title={String(value)}>{value}</dd>
                        </div>
                    ))}
                </dl>
            )}

            {error && <div className="text-red-600 text-sm">{error}</div>}

            {raw.length > 0 && (
                <>
                    <Plot
                        data={[
                            {
                                x: sampleX,
                                y: raw,
                                type: "scatter",
                                mode: "lines",
                                name: "Raw",
                                line: { color: "blue", width: 1 },
                            },
                            {
                                x: sampleX,
                                y: filteredFrame,
                                type: "scatter",
                                mode: "lines",
                                name: filterMethod === "matched" ? "Matched" : "Filter",
                                line: { color: "green", width: 1 },
                                visible: "legendonly",
                            },
                            {
                                x: sampleX,
                                y: envelopeFrame,
                                type: "scatter",
                                mode: "lines",
                                name: "Envelope",
                                line: { color: "fuchsia", width: 1 },
                                visible: "legendonly",
                            },
                        ] as Plotly.Data[]}
                        layout={{
                            autosize: true,
                            height: 320,
                            margin: { l: 48, r: 16, t: 28, b: 40 },
                            title: {
                                text: anyTrackedVisible
                                    ? "Signal — colored gates = search regions; dotted = tracked sample"
                                    : "Signal — select a gate, drag to seed; click legend to toggle traces",
                                font: { size: 13 },
                            },
                            xaxis: { title: { text: "Sample" } },
                            yaxis: { title: { text: "ADC" }, range: [-2000, 2000] },
                            showlegend: true,
                            legend: { orientation: "h" },
                            dragmode: activeTracked ? "zoom" : "select",
                            selectdirection: "h",
                            shapes: rfShapes,
                            uirevision: "offline-signal",
                        }}
                        config={{
                            responsive: true,
                            displayModeBar: true,
                            modeBarButtonsToRemove: ["lasso2d"],
                        }}
                        onSelected={handleSelected}
                        onClick={handleClick}
                        className="w-full"
                        useResizeHandler
                        style={{ width: "100%" }}
                    />

                    <div className="flex w-full flex-wrap items-center gap-3 text-sm">
                        <label className="flex items-center gap-2 shrink-0">
                            <span className="font-medium text-gray-700">Filter method</span>
                            <select
                                className="border rounded px-2 py-1 bg-white"
                                value={filterMethod}
                                onChange={(e) =>
                                    setFilterMethod(e.target.value as TrackFilterMethod)
                                }
                            >
                                <option value="bandpass">Bandpass</option>
                                <option value="matched">Matched</option>
                            </select>
                        </label>
                        {filterMethod === "bandpass" ? (
                            <div className="flex min-w-0 flex-1 items-center gap-3">
                                <span className="w-16 shrink-0 text-right tabular-nums text-gray-600">
                                    {(lowCutHz / 1e6).toFixed(2)} MHz
                                </span>
                                <div className="min-w-0 flex-1 px-1">
                                    <RangeSlider
                                        min={minLowCutHz(samplingFreq)}
                                        max={maxHighCutHz(samplingFreq)}
                                        step={samplingFreq / 1e4}
                                        value={[lowCutHz, highCutHz]}
                                        onInput={(i) => {
                                            const [low, high] = i;
                                            setLowCutHz(low);
                                            setHighCutHz(high);
                                        }}
                                    />
                                </div>
                                <span className="w-16 shrink-0 tabular-nums text-gray-600">
                                    {(highCutHz / 1e6).toFixed(2)} MHz
                                </span>
                            </div>
                        ) : (
                            <div className="flex flex-wrap items-center gap-3 text-gray-700">
                                <label className="flex items-center gap-1.5">
                                    <span className="text-gray-600 shrink-0">Pulse</span>
                                    <input
                                        type="number"
                                        className="w-20 border rounded px-2 py-1 bg-white tabular-nums"
                                        step={0.01}
                                        min={0.01}
                                        value={Number((matchedPulseFreqHz / 1e6).toFixed(3))}
                                        onChange={(e) => {
                                            const mhz = Number(e.target.value);
                                            if (!Number.isFinite(mhz) || mhz <= 0) return;
                                            setMatchedPulseFreqHz(mhz * 1e6);
                                        }}
                                    />
                                    <span className="text-gray-600">MHz</span>
                                </label>
                                <label className="flex items-center gap-1.5">
                                    <span className="text-gray-600 shrink-0">Cycles</span>
                                    <input
                                        type="number"
                                        className="w-16 border rounded px-2 py-1 bg-white tabular-nums"
                                        step={1}
                                        min={1}
                                        value={matchedNumPulses}
                                        onChange={(e) => {
                                            const n = Math.round(Number(e.target.value));
                                            if (!Number.isFinite(n) || n < 1) return;
                                            setMatchedNumPulses(n);
                                        }}
                                    />
                                </label>
                            </div>
                        )}
                    </div>

                </>
            )}

            <div className="border rounded p-3 space-y-3 bg-gray-50">
                <div className="flex flex-wrap items-center justify-between gap-2">
                    <h3 className="font-medium text-sm">Peak tracking</h3>
                    <div className="flex flex-wrap items-center gap-2">
                        <span className="text-xs text-gray-500">
                            {anyTrackedVisible
                                ? "Results are from the last Track run per gate — change settings and Track again to update."
                                : trackMethod === "xcorr"
                                  ? "Select a gate, drag a template window on the echo, then Track with Window XC."
                                  : "Select a gate, set seed/settings, then Track. Enable gates to show them on plots."}
                        </span>
                        <button
                            type="button"
                            onClick={handleApplySeedsToAllChannels}
                            disabled={savingGates}
                            className="bg-blue-600 hover:bg-blue-700 text-white rounded px-2 py-1 text-xs disabled:opacity-50"
                        >
                            Apply seeds to all channels
                        </button>
                        <button
                            type="button"
                            onClick={() => void handleSaveGates()}
                            disabled={savingGates}
                            className="bg-slate-700 hover:bg-slate-800 text-white rounded px-2 py-1 text-xs disabled:opacity-50"
                        >
                            {savingGates ? "…" : "Save gates & tracks"}
                        </button>
                        <button
                            type="button"
                            onClick={() => void handleLoadGates()}
                            disabled={savingGates}
                            className="bg-gray-200 hover:bg-gray-300 text-gray-800 rounded px-2 py-1 text-xs disabled:opacity-50"
                        >
                            Load gates
                        </button>
                    </div>
                </div>

                <div className="flex flex-wrap gap-2">
                    {GATE_IDS.map((id) => {
                        const colors = GATE_COLORS[id];
                        const gate = gates[id];
                        const isActive = id === activeGateId;
                        return (
                            <div
                                key={id}
                                className={`flex items-center gap-2 rounded border px-2 py-1.5 text-sm ${colors.chip} ${isActive ? colors.chipActive : "bg-white"}`}
                            >
                                <label className="flex items-center gap-1.5 cursor-pointer" title="Show on plots / include in Track all">
                                    <input
                                        type="checkbox"
                                        checked={gate.enabled}
                                        onChange={(e) => updateGate(id, { enabled: e.target.checked })}
                                    />
                                    <span className="sr-only">Enable {colors.name}</span>
                                </label>
                                <button
                                    type="button"
                                    className="font-medium"
                                    onClick={() => setActiveGateId(id)}
                                >
                                    {colors.name}
                                    {gate.peaks ? " ●" : ""}
                                </button>
                            </div>
                        );
                    })}
                </div>

                <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-8 gap-3">
                    <label className="text-sm">
                        <div className="mb-1 text-gray-600">Method</div>
                        <select
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={trackMethod}
                            onChange={(e) => setTrackMethod(e.target.value as TrackMethod)}
                        >
                            <option value="peak">Peak detection</option>
                            <option value="xcorr">Window XC</option>
                        </select>
                    </label>
                    <label className="text-sm">
                        <div className="mb-1 text-gray-600">Track on</div>
                        <select
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={activeGate.signalSource}
                            onChange={(e) =>
                                updateGate(activeGateId, {
                                    signalSource: e.target.value as TrackSignalSource,
                                })
                            }
                        >
                            <option value="raw">Raw</option>
                            <option value="filtered">Filtered</option>
                            <option value="envelope">Envelope</option>
                        </select>
                    </label>
                    <label className="text-sm">
                        <div className="mb-1 text-gray-600">Min sample</div>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={activeGate.minSample}
                            min={0}
                            max={Math.max(0, numSamples - 1)}
                            title="Ignore peaks before this sample (early noise)"
                            onChange={(e) =>
                                updateGate(activeGateId, {
                                    minSample: Math.max(0, Number(e.target.value)),
                                })
                            }
                        />
                    </label>
                    <label className="text-sm">
                        <div className="mb-1 text-gray-600">Max sample</div>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={activeEffectiveMax}
                            min={0}
                            max={Math.max(0, numSamples - 1)}
                            title="Ignore peaks after this sample (late clutter)"
                            onChange={(e) =>
                                updateGate(activeGateId, {
                                    maxSample: Math.max(0, Number(e.target.value)),
                                })
                            }
                        />
                    </label>
                    <label className="text-sm">
                        <div className="mb-1 text-gray-600">
                            {trackMethod === "xcorr" ? "Template start" : "Seed start"}
                        </div>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white disabled:bg-gray-100"
                            value={activeGate.seedStart}
                            min={0}
                            max={Math.max(0, numSamples - 1)}
                            disabled={activeTracked}
                            onChange={(e) =>
                                updateGate(activeGateId, { seedStart: Number(e.target.value) })
                            }
                        />
                    </label>
                    <label className="text-sm">
                        <div className="mb-1 text-gray-600">
                            {trackMethod === "xcorr" ? "Template end" : "Seed end"}
                        </div>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white disabled:bg-gray-100"
                            value={activeGate.seedEnd}
                            min={0}
                            max={Math.max(0, numSamples - 1)}
                            disabled={activeTracked}
                            onChange={(e) =>
                                updateGate(activeGateId, { seedEnd: Number(e.target.value) })
                            }
                        />
                    </label>
                    <label className="text-sm">
                        <div className="mb-1 text-gray-600">Search radius</div>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={activeGate.searchRadius}
                            min={0}
                            onChange={(e) =>
                                updateGate(activeGateId, {
                                    searchRadius: Math.max(0, Number(e.target.value)),
                                })
                            }
                        />
                    </label>
                    <div className="flex flex-col gap-1.5 justify-end col-span-2 sm:col-span-3 lg:col-span-1">
                        <div className="flex gap-1.5">
                            <button
                                type="button"
                                onClick={() => void handleTrackSelected()}
                                disabled={tracking || !filename}
                                className="flex-1 bg-green-600 hover:bg-green-700 text-white rounded px-2 py-1.5 text-xs disabled:opacity-50"
                                title="Track the selected gate only"
                            >
                                {tracking ? "…" : "Track"}
                            </button>
                            <button
                                type="button"
                                onClick={handleClearSelected}
                                disabled={!activeGate.peaks}
                                className="bg-gray-200 hover:bg-gray-300 text-gray-800 rounded px-2 py-1.5 text-xs disabled:opacity-50"
                                title="Clear the selected gate"
                            >
                                Clear
                            </button>
                        </div>
                        <div className="flex gap-1.5">
                            <button
                                type="button"
                                onClick={() => void handleTrackAllEnabled()}
                                disabled={tracking || !filename}
                                className="flex-1 bg-emerald-700 hover:bg-emerald-800 text-white rounded px-2 py-1.5 text-xs disabled:opacity-50"
                                title="Track every enabled gate"
                            >
                                Track all
                            </button>
                            <button
                                type="button"
                                onClick={handleClearAll}
                                disabled={!gates.some((g) => g.peaks !== null)}
                                className="bg-gray-200 hover:bg-gray-300 text-gray-800 rounded px-2 py-1.5 text-xs disabled:opacity-50"
                                title="Clear all gates"
                            >
                                Clear all
                            </button>
                        </div>
                    </div>
                </div>
                {trackError && <div className="text-red-600 text-sm">{trackError}</div>}
            </div>

            <div className="border rounded p-3 space-y-3 bg-gray-50">
                <div className="flex flex-wrap items-center justify-between gap-2">
                    <h3 className="font-medium text-sm">Trial checkpoints</h3>
                    <div className="flex flex-wrap items-center gap-2">
                        <span className="text-xs text-gray-500">
                            Channel-local frames shared by all TX/RX configs. Current frame: {frameIndex}
                        </span>
                        <button
                            type="button"
                            onClick={() => void handleSaveCheckpoints()}
                            disabled={savingCheckpoints}
                            className="bg-slate-700 hover:bg-slate-800 text-white rounded px-2 py-1 text-xs disabled:opacity-50"
                        >
                            {savingCheckpoints ? "…" : "Save checkpoints"}
                        </button>
                        <button
                            type="button"
                            onClick={() => void handleLoadCheckpoints()}
                            disabled={savingCheckpoints}
                            className="bg-gray-200 hover:bg-gray-300 text-gray-800 rounded px-2 py-1 text-xs disabled:opacity-50"
                        >
                            Load checkpoints
                        </button>
                    </div>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                    <div className="rounded border bg-white px-2 py-2 space-y-1.5">
                        <div className="flex items-center justify-between gap-2">
                            <span className="text-xs font-medium" style={{ color: CHECKPOINT_COLORS.start }}>
                                Start
                            </span>
                            <button
                                type="button"
                                onClick={() => setStartFrame(frameIndex)}
                                className="bg-emerald-600 hover:bg-emerald-700 text-white rounded px-2 py-1 text-xs"
                            >
                                Set start
                            </button>
                        </div>
                        <div className="text-sm tabular-nums">
                            {startFrame === null ? "—" : `frame ${startFrame}`}
                        </div>
                    </div>
                    <div className="rounded border bg-white px-2 py-2 space-y-1.5">
                        <div className="flex items-center justify-between gap-2">
                            <span className="text-xs font-medium" style={{ color: CHECKPOINT_COLORS.mid }}>
                                Mid (peak)
                            </span>
                            <button
                                type="button"
                                onClick={() => setMidFrame(frameIndex)}
                                className="bg-red-600 hover:bg-red-700 text-white rounded px-2 py-1 text-xs"
                            >
                                Set mid
                            </button>
                        </div>
                        <div className="text-sm tabular-nums">
                            {midFrame === null ? "—" : `frame ${midFrame}`}
                        </div>
                    </div>
                    <div className="rounded border bg-white px-2 py-2 space-y-1.5">
                        <div className="flex items-center justify-between gap-2">
                            <span className="text-xs font-medium" style={{ color: CHECKPOINT_COLORS.end }}>
                                End
                            </span>
                            <button
                                type="button"
                                onClick={() => setEndFrame(frameIndex)}
                                className="bg-violet-600 hover:bg-violet-700 text-white rounded px-2 py-1 text-xs"
                            >
                                Set end
                            </button>
                        </div>
                        <div className="text-sm tabular-nums">
                            {endFrame === null ? "—" : `frame ${endFrame}`}
                        </div>
                    </div>
                </div>
                <div className="grid grid-cols-2 sm:grid-cols-5 gap-2">
                    <label className="text-xs space-y-1">
                        <span className="text-gray-600">Volume (mL)</span>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={volumeMl}
                            onChange={(e) => setVolumeMl(e.target.value)}
                            placeholder="e.g. 10"
                        />
                    </label>
                    <label className="text-xs space-y-1">
                        <span className="text-gray-600">Tube position</span>
                        <select
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={tubePosition}
                            onChange={(e) =>
                                setTubePosition(
                                    e.target.value as "" | "center" | "end_A" | "end_B",
                                )
                            }
                        >
                            <option value="">—</option>
                            <option value="center">center</option>
                            <option value="end_A">end_A</option>
                            <option value="end_B">end_B</option>
                        </select>
                    </label>
                    <label className="text-xs space-y-1">
                        <span className="text-gray-600">Angle (°)</span>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={angleDeg}
                            onChange={(e) => setAngleDeg(e.target.value)}
                            placeholder="e.g. 0"
                        />
                    </label>
                    <label className="text-xs space-y-1">
                        <span className="text-gray-600">Repeat</span>
                        <input
                            type="number"
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={repeat}
                            onChange={(e) => setRepeat(e.target.value)}
                            placeholder="e.g. 1"
                        />
                    </label>
                    <label className="text-xs space-y-1 col-span-2 sm:col-span-1">
                        <span className="text-gray-600">Notes</span>
                        <input
                            type="text"
                            className="w-full border rounded px-2 py-1 bg-white"
                            value={checkpointNotes}
                            onChange={(e) => setCheckpointNotes(e.target.value)}
                            placeholder="optional"
                        />
                    </label>
                </div>
            </div>

            {depthTraces.length > 0 && (
                <Plot
                    data={depthTraces}
                    layout={{
                        autosize: true,
                        height: 320,
                        margin: { l: 48, r: 16, t: 28, b: 40 },
                        title: { text: "Tracked depth vs frame", font: { size: 13 } },
                        xaxis: { title: { text: "Frame" } },
                        yaxis: { title: { text: "Depth [mm]" }, autorange: true },
                        showlegend: true,
                        legend: { orientation: "h" },
                        uirevision: "track-series",
                        shapes: checkpointShapes,
                    }}
                    config={{ responsive: true, displayModeBar: false }}
                    className="w-full"
                    useResizeHandler
                    style={{ width: "100%" }}
                />
            )}

            {tubeMetrics.series.length > 0 && (
                <div className="border rounded p-3 space-y-3 bg-gray-50">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                        <h3 className="font-medium text-sm">Tube metrics</h3>
                        <span className="text-xs text-gray-500">
                            G1 top outer → G2 top inner → G3 bottom inner → G4 bottom outer
                            {tubeMetrics.baselineFrame !== null && (
                                <> · Δ vs frame {tubeMetrics.baselineFrame}</>
                            )}
                        </span>
                    </div>
                    <div className="flex flex-wrap items-center gap-3 text-sm">
                        <label className="flex items-center gap-2 grow min-w-0">
                            <span className="shrink-0 text-gray-600">Frame</span>
                            <input
                                type="range"
                                min={0}
                                max={maxIndex}
                                value={frameIndex}
                                onInput={(e) => handleScrub(e.currentTarget.value)}
                                onChange={(e) => handleScrub(e.target.value)}
                                className="grow min-w-32"
                            />
                            <span className="font-mono shrink-0">
                                {frameIndex} / {maxIndex}
                            </span>
                        </label>
                        <label className="flex items-center gap-1.5 shrink-0">
                            <span className="text-gray-600">Smooth</span>
                            <select
                                className="border rounded px-2 py-1 bg-white"
                                value={tubeSmoothMethod}
                                onChange={(e) =>
                                    setTubeSmoothMethod(e.target.value as TubeSmoothMethod)
                                }
                            >
                                <option value="none">None</option>
                                <option value="movingAverage">Moving average</option>
                                <option value="median">Median</option>
                            </select>
                        </label>
                        <label className="flex items-center gap-1.5 shrink-0">
                            <span className="text-gray-600">Window</span>
                            <input
                                type="number"
                                className="w-16 border rounded px-2 py-1 bg-white disabled:bg-gray-100 tabular-nums"
                                min={1}
                                step={2}
                                value={tubeSmoothWindow}
                                disabled={tubeSmoothMethod === "none"}
                                onChange={(e) =>
                                    setTubeSmoothWindow(
                                        normalizeSmoothWindow(Number(e.target.value)),
                                    )
                                }
                            />
                        </label>
                    </div>
                    <dl className="grid grid-cols-1 sm:grid-cols-4 gap-2 text-sm">
                        {[
                            {
                                label: "Top thickness",
                                value: formatMm(tubeCurrent.top),
                                delta: formatDeltaMm(tubeCurrent.dTop),
                            },
                            {
                                label: "Internal diameter",
                                value: formatMm(tubeCurrent.id),
                                delta: formatDeltaMm(tubeCurrent.dId),
                            },
                            {
                                label: "Bottom thickness",
                                value: formatMm(tubeCurrent.bot),
                                delta: formatDeltaMm(tubeCurrent.dBot),
                            },
                            {
                                label: "Overall diameter",
                                value: formatMm(tubeCurrent.overall),
                                delta: formatDeltaMm(tubeCurrent.dOverall),
                            },
                        ].map((card) => (
                            <div
                                key={card.label}
                                className="rounded border border-gray-200 bg-white px-2 py-1.5 min-w-0"
                            >
                                <dt className="text-gray-500 text-xs">{card.label}</dt>
                                <dd className="font-mono text-gray-900">
                                    {card.value}
                                    <span className="text-gray-500"> mm</span>
                                    <span className="ml-2 text-xs text-gray-600">
                                        (Δ {card.delta} mm)
                                    </span>
                                </dd>
                            </div>
                        ))}
                    </dl>
                    <Plot
                        data={tubeMetricTraces}
                        layout={{
                            autosize: true,
                            height: 280,
                            margin: { l: 52, r: 16, t: 28, b: 40 },
                            title: { text: "Tube metrics vs frame", font: { size: 13 } },
                            xaxis: { title: { text: "Frame" } },
                            yaxis: {
                                title: { text: "Thickness / diameter [mm]" },
                                autorange: true,
                            },
                            showlegend: true,
                            legend: { orientation: "h" },
                            uirevision: "tube-metrics",
                            shapes: checkpointShapes,
                        }}
                        config={{ responsive: true, displayModeBar: false }}
                        className="w-full"
                        useResizeHandler
                        style={{ width: "100%" }}
                    />
                </div>
            )}
        </div>
    );
}
