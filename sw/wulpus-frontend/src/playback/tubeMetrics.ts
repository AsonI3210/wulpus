/** Gate roles (near → far): top outer, top inner, bottom inner, bottom outer. */

export type TubeMetricPoint = {
    frame: number;
    topThicknessMm: number;
    internalDiameterMm: number;
    bottomThicknessMm: number;
    /** Outer-to-outer diameter (top outer → bottom outer). */
    overallDiameterMm: number;
};

export type TubeMetricsResult = {
    series: TubeMetricPoint[];
    /** First frame with all four ordered locks */
    baselineFrame: number | null;
    baseline: Omit<TubeMetricPoint, "frame"> | null;
};

export type TubeSmoothMethod = "none" | "movingAverage" | "median";

type GatePeaks = {
    enabled: boolean;
    peaks: (number | null)[] | null;
};

/**
 * Derive wall thicknesses, internal diameter, and overall diameter from four gated tracks.
 * Only frames with real (non-null) locks and strictly increasing depths are kept.
 */
export function computeTubeMetrics(
    gates: GatePeaks[],
    sampleToDepthMm: (sample: number) => number,
): TubeMetricsResult {
    const empty: TubeMetricsResult = { series: [], baselineFrame: null, baseline: null };
    if (gates.length < 4) return empty;
    if (!gates.every((g) => g.enabled && g.peaks !== null && g.peaks.length > 0)) {
        return empty;
    }

    const n = Math.min(...gates.map((g) => g.peaks!.length));
    const series: TubeMetricPoint[] = [];

    for (let t = 0; t < n; t++) {
        const s0 = gates[0].peaks![t];
        const s1 = gates[1].peaks![t];
        const s2 = gates[2].peaks![t];
        const s3 = gates[3].peaks![t];
        if (s0 === null || s1 === null || s2 === null || s3 === null) continue;

        const d0 = sampleToDepthMm(s0);
        const d1 = sampleToDepthMm(s1);
        const d2 = sampleToDepthMm(s2);
        const d3 = sampleToDepthMm(s3);
        if (!(d0 < d1 && d1 < d2 && d2 < d3)) continue;

        series.push({
            frame: t,
            topThicknessMm: d1 - d0,
            internalDiameterMm: d2 - d1,
            bottomThicknessMm: d3 - d2,
            overallDiameterMm: d3 - d0,
        });
    }

    if (series.length === 0) return empty;

    const first = series[0];
    return {
        series,
        baselineFrame: first.frame,
        baseline: {
            topThicknessMm: first.topThicknessMm,
            internalDiameterMm: first.internalDiameterMm,
            bottomThicknessMm: first.bottomThicknessMm,
            overallDiameterMm: first.overallDiameterMm,
        },
    };
}

/** Normalize window to odd integer ≥ 1. */
export function normalizeSmoothWindow(window: number): number {
    let w = Math.round(window);
    if (!Number.isFinite(w) || w < 1) w = 1;
    if (w % 2 === 0) w += 1;
    return w;
}

function medianOf(values: number[]): number {
    const sorted = [...values].sort((a, b) => a - b);
    const mid = Math.floor(sorted.length / 2);
    if (sorted.length % 2 === 1) return sorted[mid];
    return (sorted[mid - 1] + sorted[mid]) / 2;
}

/**
 * Smooth a 1D series by point index (centered window; edges use available samples).
 */
export function smoothSeries(
    values: number[],
    method: TubeSmoothMethod,
    window: number,
): number[] {
    if (method === "none" || values.length === 0) return [...values];
    const w = normalizeSmoothWindow(window);
    if (w <= 1) return [...values];
    const half = Math.floor(w / 2);
    const out = new Array<number>(values.length);
    for (let i = 0; i < values.length; i++) {
        const lo = Math.max(0, i - half);
        const hi = Math.min(values.length - 1, i + half);
        const slice = values.slice(lo, hi + 1);
        if (method === "median") {
            out[i] = medianOf(slice);
        } else {
            out[i] = slice.reduce((a, b) => a + b, 0) / slice.length;
        }
    }
    return out;
}

/**
 * Apply smoothing to tube metric series. Baseline/Δ use the smoothed series
 * so cards match the plot.
 */
export function applyTubeSmoothing(
    result: TubeMetricsResult,
    method: TubeSmoothMethod,
    window: number,
): TubeMetricsResult {
    if (result.series.length === 0 || method === "none") return result;

    const top = smoothSeries(
        result.series.map((p) => p.topThicknessMm),
        method,
        window,
    );
    const id = smoothSeries(
        result.series.map((p) => p.internalDiameterMm),
        method,
        window,
    );
    const bot = smoothSeries(
        result.series.map((p) => p.bottomThicknessMm),
        method,
        window,
    );
    const od = smoothSeries(
        result.series.map((p) => p.overallDiameterMm),
        method,
        window,
    );

    const series: TubeMetricPoint[] = result.series.map((p, i) => ({
        frame: p.frame,
        topThicknessMm: top[i],
        internalDiameterMm: id[i],
        bottomThicknessMm: bot[i],
        overallDiameterMm: od[i],
    }));

    const first = series[0];
    return {
        series,
        baselineFrame: first.frame,
        baseline: {
            topThicknessMm: first.topThicknessMm,
            internalDiameterMm: first.internalDiameterMm,
            bottomThicknessMm: first.bottomThicknessMm,
            overallDiameterMm: first.overallDiameterMm,
        },
    };
}

export function formatMm(value: number | null | undefined, digits = 2): string {
    if (value === null || value === undefined || Number.isNaN(value)) return "—";
    return value.toFixed(digits);
}

export function formatDeltaMm(value: number | null | undefined, digits = 2): string {
    if (value === null || value === undefined || Number.isNaN(value)) return "—";
    const sign = value > 0 ? "+" : "";
    return `${sign}${value.toFixed(digits)}`;
}
