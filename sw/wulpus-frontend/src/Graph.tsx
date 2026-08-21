import type Plotly from 'plotly.js';
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Plot from 'react-plotly.js';
import { BEAMFORMERS, bmodeLinearToDisplayDb, saDasBeamform, type BeamformerType, type ReceiveApodizationWindow } from './beamforming';
import { bandpassFIR, hilbertEnvelope, toggleFullscreen } from './helper';
import { transducerConfig } from './transducerConfig';
import { countFilledTxRxPairs, type TxRxRfStore } from './txRxRfStore';
import type { DataFrame, UsConfig } from './websocket-types';
import RangeSlider from 'react-range-slider-input';

const TIME_ZERO_OFFSET_STORAGE_KEY = 'wulpus-time-zero-offset-samples-v1';
const CLASSICAL_LATERAL_FOV_MM = 1.5 * transducerConfig.pitchM * 1e3;
const CLASSICAL_DYNAMIC_RANGE_DB = transducerConfig.beamforming.dynamicRangeDb;

function getInitialTimeZeroOffsetSamples() {
    if (typeof window === 'undefined') return transducerConfig.beamforming.timeZeroOffsetSamples;
    const raw = localStorage.getItem(TIME_ZERO_OFFSET_STORAGE_KEY);
    if (raw === null) return transducerConfig.beamforming.timeZeroOffsetSamples;
    const parsed = Number(raw);
    return Number.isFinite(parsed) ? parsed : transducerConfig.beamforming.timeZeroOffsetSamples;
}

function beamformerLabel(bf: BeamformerType): string {
    if (bf === 'das') return 'Delay-and-Sum (DAS)';
    if (bf === 'gcf') return 'DAS + GCF';
    if (bf === 'sa-das') return 'SA DAS (TX+RX round-trip)';
    return bf;
}

export function Graph(props: {
    dataFrame: DataFrame | undefined;
    bmodeBuffer: number[][];
    txRxRfStore: TxRxRfStore;
    peaksPerChannel: number[][];
    usConfig: UsConfig;
}) {
    const { dataFrame, bmodeBuffer, txRxRfStore, peaksPerChannel, usConfig } = props;
    const data = dataFrame?.measurement.data ?? [];
    const wavelet_transform = dataFrame?.wavelet ?? [];
    const peaks = dataFrame?.peaks ?? [];
    const sampling_freq = usConfig.sampling_freq;
    const plotContainerRef = useRef<HTMLDivElement | null>(null);
    const [viewMode, setViewMode] = useState<'signal' | 'channelBMode' | 'classicalBMode' | 'classicalBModeSimple'>('signal');
    const [beamformer, setBeamformer] = useState<BeamformerType>(transducerConfig.beamforming.defaultBeamformer);
    const [receiveApodizationWindow, setReceiveApodizationWindow] = useState<ReceiveApodizationWindow>(transducerConfig.beamforming.receiveApodizationWindow);
    const [receiveFNumber, setReceiveFNumber] = useState<number>(transducerConfig.beamforming.receiveFNumber);
    const [timeZeroOffsetSamples, setTimeZeroOffsetSamples] = useState<number>(getInitialTimeZeroOffsetSamples);
    const [calibrationMode, setCalibrationMode] = useState<boolean>(false);
    const UPSAMPLING_FACTOR = 10

    // fullscreen graph support
    const [isFullscreen, setIsFullscreen] = useState(false);

    // track fullscreen changes
    useEffect(() => {
        const onFsChange = () => setIsFullscreen(Boolean(document.fullscreenElement));
        document.addEventListener('fullscreenchange', onFsChange);
        return () => document.removeEventListener('fullscreenchange', onFsChange);
    }, []);

    // compute filter/envelope just-in-time before rendering
    const minLowCutHz = useCallback((sampling_freq: number) => sampling_freq / 2 * 0.1, []);
    const maxHighCutHz = useCallback((sampling_freq: number) => sampling_freq / 2 * 0.9, []);
    const [lowCutHz, setLowCutHz] = useState(minLowCutHz(sampling_freq));
    const [highCutHz, setHighCutHz] = useState(maxHighCutHz(sampling_freq));
    const filteredFrame = data ? bandpassFIR(data, sampling_freq, lowCutHz, highCutHz, 31) : [];
    const envelopeFrame = filteredFrame.length ? hilbertEnvelope(filteredFrame, 101) : [];

    useEffect(() => {
        setLowCutHz(minLowCutHz(sampling_freq));
        setHighCutHz(maxHighCutHz(sampling_freq));
    }, [sampling_freq, setHighCutHz, minLowCutHz, maxHighCutHz]);

    useEffect(() => {
        if (viewMode === 'classicalBModeSimple' && beamformer === 'sa-das') {
            setBeamformer('das');
        }
    }, [viewMode, beamformer]);

    // Rx channels for current frame (if provided)

    // Vertical line shapes for the time-domain (non B-mode) plot spanning full height
    const signalPeakShapes: Partial<Plotly.Shape>[] = peaks.map(p => ({
        type: 'line', x0: p, x1: p, xref: 'x', yref: 'paper', y0: 0, y1: 1,
        line: { color: 'rgba(255,140,0,0.35)', width: 2, dash: 'dot' }, layer: 'below'
    }));

    const spacerShape: Partial<Plotly.Shape> = {
        type: 'rect', x0: 0, x1: dataFrame?.spacer_region[1] ?? 0, xref: 'x', yref: 'paper', y0: 0, y1: 1,
        line: { color: 'rgba(100,120,135,0.35)' }, fillcolor: 'rgba(100,120,135,0.35)', layer: 'below'
    }

    // For B-Mode heatmap: draw peak lines only over the rows (channels) that belong to this measurement's rx set.
    // Heatmap implicit y coordinates: row indices 0..N-1. We'll span each channel row from (ch-0.5) to (ch+0.5)
    const bmodePeakShapes: Partial<Plotly.Shape>[] = [];
    if (peaksPerChannel && peaksPerChannel.length) {
        for (let ch = 0; ch < peaksPerChannel.length; ch++) {
            const chPeaks = peaksPerChannel[ch];
            if (!chPeaks || !chPeaks.length) continue;
            if (ch < 0 || ch >= bmodeBuffer.length) continue;
            for (const p of chPeaks) {
                bmodePeakShapes.push({
                    type: 'line',
                    x0: p, x1: p,
                    xref: 'x', yref: 'y',
                    y0: ch - 0.5, y1: ch + 0.5,
                    line: { color: 'rgba(255,140,0,0.55)', width: 2, dash: 'dot' },
                    layer: 'above'
                });
            }
        }
    }

    const filledTxRxPairs = useMemo(() => countFilledTxRxPairs(txRxRfStore), [txRxRfStore]);

    const classicalBModeResult = useMemo(() => {
        const isSimpleMode = viewMode === 'classicalBModeSimple';
        const commonOpts = {
            samplingFreqHz: sampling_freq,
            transducerConfig,
            tgcSlope: 0,
            receiveApodizationWindow: isSimpleMode ? 'none' as const : receiveApodizationWindow,
            receiveFNumber: isSimpleMode ? 0 : receiveFNumber,
            apodizationEnabled: !isSimpleMode,
            timeZeroOffsetSamples: timeZeroOffsetSamples,
        };

        if (beamformer === 'sa-das') {
            return saDasBeamform(txRxRfStore, commonOpts);
        }

        const fn = BEAMFORMERS[beamformer];
        if (!fn) return { image: [[]] as number[][], lateralXMm: [] as number[] };
        return fn(bmodeBuffer, commonOpts);
    }, [
        beamformer,
        bmodeBuffer,
        txRxRfStore,
        sampling_freq,
        receiveApodizationWindow,
        receiveFNumber,
        timeZeroOffsetSamples,
        viewMode,
    ]);

    const classicalBModeImage = classicalBModeResult.image;

    const classicalDepthByLateralImage = useMemo(() => {
        if (!classicalBModeImage.length || !classicalBModeImage[0]?.length) return [[]];
        const nLines = classicalBModeImage.length;
        const nDepth = classicalBModeImage[0].length;
        const out = Array.from({ length: nDepth }, () => new Array<number>(nLines).fill(0));
        for (let line = 0; line < nLines; line++) {
            for (let depth = 0; depth < nDepth; depth++) {
                out[depth][line] = classicalBModeImage[line][depth];
            }
        }
        return out;
    }, [classicalBModeImage]);

    const prepadSamples = transducerConfig.preprocessing.prepadZerosSamples ?? 0;

    const classicalDisplayImage = useMemo(() => {
        if (!classicalDepthByLateralImage.length) return [[]];
        const startIdx = Math.min(prepadSamples, Math.max(0, classicalDepthByLateralImage.length - 1));
        return classicalDepthByLateralImage.slice(startIdx);
    }, [classicalDepthByLateralImage, prepadSamples]);

    const classicalDisplayDb = useMemo(
        () => bmodeLinearToDisplayDb(classicalDisplayImage, CLASSICAL_DYNAMIC_RANGE_DB),
        [classicalDisplayImage]
    );

    const classicalXAxisMm = classicalBModeResult.lateralXMm;

    const classicalYAxisMm = useMemo(() => {
        const nDepth = classicalDisplayImage.length;
        if (nDepth === 0) return [];
        const fs = transducerConfig.samplingFreqHz;
        const c = transducerConfig.soundSpeedMps;
        return Array.from({ length: nDepth }, (_, i) => (((i + prepadSamples - timeZeroOffsetSamples) / fs) * c / 2) * 1e3);
    }, [classicalDisplayImage.length, prepadSamples, timeZeroOffsetSamples]);

    const simpleTimeZeroOffsetSamples = transducerConfig.beamforming.timeZeroOffsetSamples;
    /** Standard classical B-mode: depth axis starts at 0 mm (relative to first displayed row). Advanced mode keeps absolute depth labels. */
    const classicalYAxisMmSimple = useMemo(() => {
        const nDepth = classicalDisplayImage.length;
        if (nDepth === 0) return [];
        const fs = transducerConfig.samplingFreqHz;
        const c = transducerConfig.soundSpeedMps;
        const absoluteMm = Array.from({ length: nDepth }, (_, i) => (((i + prepadSamples - simpleTimeZeroOffsetSamples) / fs) * c / 2) * 1e3);
        const y0 = absoluteMm[0] ?? 0;
        return absoluteMm.map((y) => y - y0);
    }, [classicalDisplayImage.length, prepadSamples, simpleTimeZeroOffsetSamples]);

    return (
        <div ref={plotContainerRef} className="bg-white p-4">
            <div className="h-[400px]">
                {viewMode === 'channelBMode' ? (
                    <Plot
                        data={[{
                            z: bmodeBuffer.length ? bmodeBuffer : [[]],
                            type: 'heatmap',
                            colorscale: 'Viridis',
                            reversescale: true,
                        }] as Plotly.Data[]}
                        useResizeHandler
                        style={{ width: "100%", height: "100%" }}
                        layout={{
                            autosize: true,
                            margin: { t: 10, r: 10, b: 30, l: 40 },
                            shapes: [...bmodePeakShapes, spacerShape],
                            yaxis: { autorange: true, title: { text: 'Channel' } },
                        }}
                    />
                ) : viewMode === 'classicalBMode' || viewMode === 'classicalBModeSimple' ? (
                    <Plot
                        data={[{
                            z: classicalDisplayDb.length ? classicalDisplayDb : [[]],
                            x: classicalXAxisMm,
                            y: viewMode === 'classicalBModeSimple' ? classicalYAxisMmSimple : classicalYAxisMm,
                            type: 'heatmap',
                            colorscale: 'Greys',
                            reversescale: false,
                            zsmooth: 'best',
                            zmin: -CLASSICAL_DYNAMIC_RANGE_DB,
                            zmax: 0,
                            colorbar: { title: { text: 'dB' } },
                            hovertemplate: 'Lateral: %{x:.2f} mm<br>Depth: %{y:.2f} mm<br>Intensity: %{z:.1f} dB<extra></extra>',
                        }] as Plotly.Data[]}
                        useResizeHandler
                        style={{ width: "100%", height: "100%" }}
                        layout={{
                            autosize: true,
                            margin: { t: 10, r: 10, b: 40, l: 50 },
                            xaxis: {
                                title: { text: 'Lateral [mm]' },
                                range: [-CLASSICAL_LATERAL_FOV_MM, CLASSICAL_LATERAL_FOV_MM],
                            },
                            yaxis: { autorange: 'reversed', title: { text: 'Depth [mm]' } },
                        }}
                    />
                ) : (
                    <Plot
                        data={([
                            {
                                x: data ? data.map((_, i) => i) : [],
                                y: data ?? [],
                                type: 'scatter', mode: 'lines', name: 'Raw', line: { color: 'blue' },
                            },
                            {
                                    x: data ? data.map((_, i) => i) : [],
                                    y: filteredFrame.length ? filteredFrame : [],
                                    type: 'scatter', mode: 'lines', name: 'Filter', line: { color: 'green' },
                                    visible: 'legendonly',
                                },
                                {
                                    x: data ? data.map((_, i) => i) : [],
                                    y: envelopeFrame.length ? envelopeFrame : [],
                                    type: 'scatter', mode: 'lines', name: 'Envelope', line: { color: 'fuchsia' },
                                    visible: 'legendonly',
                                },
                                {
                                    x: wavelet_transform ? wavelet_transform.map((_, i) => i / UPSAMPLING_FACTOR) : [],
                                    y: wavelet_transform ?? [],
                                    type: 'scatter', mode: 'lines', name: 'Wavelet Envelope', line: { color: 'red' },
                                visible: 'legendonly',
                                }
                            ]) as Plotly.Data[]}
                        useResizeHandler
                        style={{ width: "100%", height: "100%" }}
                        layout={{
                            autosize: true,
                            uirevision: "fixed",
                            showlegend: true,
                            legend: { orientation: 'h' },
                            margin: { t: 10, r: 10, b: 30, l: 40 },
                            yaxis: { range: [-2000, 2000] },
                            shapes: [...signalPeakShapes, spacerShape],
                        }}
                    />
                )}
            </div>
            <div className="flex gap-2 mt-2 flex-wrap items-center">
                <button
                    onClick={() => setViewMode((m) => (m === 'channelBMode' ? 'signal' : 'channelBMode'))}
                    className={`bg-gray-500 hover:bg-gray-600 text-white rounded p-1`}
                >
                    {viewMode === 'channelBMode' ? 'Disable' : 'Enable'} B Mode
                </button>
                <button
                    onClick={() => setViewMode((m) => (m === 'classicalBMode' ? 'signal' : 'classicalBMode'))}
                    className={`bg-indigo-600 hover:bg-indigo-700 text-white rounded p-1`}
                >
                    {viewMode === 'classicalBMode' ? 'Disable' : 'Enable'} Classical B-Mode (Advanced)
                </button>
                <button
                    onClick={() => setViewMode((m) => (m === 'classicalBModeSimple' ? 'signal' : 'classicalBModeSimple'))}
                    className={`bg-blue-600 hover:bg-blue-700 text-white rounded p-1`}
                >
                    {viewMode === 'classicalBModeSimple' ? 'Disable' : 'Enable'} Classical B-Mode
                </button>
                {(viewMode === 'classicalBMode' || viewMode === 'classicalBModeSimple') && (
                    <label className="flex items-center gap-2 text-sm">
                        <span>Beamformer:</span>
                        <select
                            value={beamformer}
                            onChange={(e) => setBeamformer(e.target.value as BeamformerType)}
                            className="border rounded px-2 py-1"
                        >
                            {(viewMode === 'classicalBMode'
                                ? transducerConfig.beamforming.supportedBeamformers
                                : transducerConfig.beamforming.supportedBeamformers.filter((bf) => bf !== 'sa-das')
                            ).map((bf) => (
                                <option key={bf} value={bf}>
                                    {beamformerLabel(bf)}
                                </option>
                            ))}
                        </select>
                    </label>
                )}
                {viewMode === 'classicalBMode' && (
                    <label className="flex items-center gap-2 text-sm">
                        <span>Rx apodization:</span>
                        <select
                            value={receiveApodizationWindow}
                            onChange={(e) => setReceiveApodizationWindow(e.target.value as ReceiveApodizationWindow)}
                            className="border rounded px-2 py-1"
                        >
                            <option value="none">None</option>
                            <option value="hanning">Hanning</option>
                        </select>
                    </label>
                )}
                {viewMode === 'classicalBMode' && (
                    <label className="flex items-center gap-2 text-sm">
                        <span>F-number:</span>
                        <input
                            type="range"
                            min={0.6}
                            max={4}
                            step={0.1}
                            value={receiveFNumber}
                            onChange={(e) => setReceiveFNumber(parseFloat(e.target.value))}
                        />
                        <span className='w-12 text-right'>{receiveFNumber.toFixed(1)}</span>
                    </label>
                )}
                {viewMode === 'classicalBMode' && (
                    <button
                        onClick={() => setCalibrationMode((v) => !v)}
                        className={`${calibrationMode ? 'bg-orange-600 hover:bg-orange-700 text-white' : 'border-gray-500 border-1 hover:bg-gray-200'} rounded p-1`}
                    >
                        {calibrationMode ? 'Disable' : 'Enable'} Calibration Mode
                    </button>
                )}
                {viewMode === 'classicalBMode' && calibrationMode && (
                    <label className="flex items-center gap-2 text-sm">
                        <span>Time-zero offset [samples]</span>
                        <input
                            type="range"
                            min={-400}
                            max={400}
                            step={1}
                            value={timeZeroOffsetSamples}
                            onChange={(e) => setTimeZeroOffsetSamples(parseInt(e.target.value, 10))}
                        />
                        <span className='w-14 text-right'>{timeZeroOffsetSamples}</span>
                    </label>
                )}
                {viewMode === 'classicalBMode' && calibrationMode && (
                    <button
                        onClick={() => localStorage.setItem(TIME_ZERO_OFFSET_STORAGE_KEY, String(timeZeroOffsetSamples))}
                        className='border-gray-500 border-1 hover:bg-gray-200 rounded p-1'
                    >
                        Save offset
                    </button>
                )}
                {viewMode === 'classicalBMode' && calibrationMode && (
                    <button
                        onClick={() => {
                            setTimeZeroOffsetSamples(transducerConfig.beamforming.timeZeroOffsetSamples);
                            localStorage.removeItem(TIME_ZERO_OFFSET_STORAGE_KEY);
                        }}
                        className='border-gray-500 border-1 hover:bg-gray-200 rounded p-1'
                    >
                        Reset offset
                    </button>
                )}
                {viewMode === 'classicalBMode' && (
                    <span className='px-2 py-0.5 text-xs rounded-md border border-gray-200 bg-white'>
                        display orientation: classical | beamformer: {beamformer} | TX-RX pairs: {filledTxRxPairs} | time-zero offset: {timeZeroOffsetSamples} samples | apodization: {receiveApodizationWindow} | f#: {receiveFNumber.toFixed(1)}
                    </span>
                )}
                {viewMode === 'classicalBModeSimple' && (
                    <span className='px-2 py-0.5 text-xs rounded-md border border-gray-200 bg-white'>
                        display orientation: classical (simple view)
                    </span>
                )}
                <button
                    onClick={() => toggleFullscreen(plotContainerRef)}
                    className={`border-gray-500 border-1 hover:bg-gray-200 rounded p-1 flex items-center justify-center`}
                >
                    {isFullscreen ? <span className="material-symbols-rounded">fullscreen_exit</span> : <span className="material-symbols-rounded">fullscreen</span>}
                </button>

                {viewMode === 'signal' && (
                    <>
                    <div className="flex grow items-center ml-4 gap-3">
                        <span>Filter: </span>
                        <div className='flex grow max-w-96 items-center justify-start gap-2'>
                            <span className='w-32'>{Math.round(lowCutHz / 1e4) / 100} MHz</span>
                            <div className='w-full'>
                                <RangeSlider
                                    min={minLowCutHz(sampling_freq)}
                                    max={maxHighCutHz(sampling_freq)}
                                    step={sampling_freq / 1e4}
                                    value={[lowCutHz, highCutHz]}
                                    onInput={i => {
                                        const [low, high] = i;
                                        setLowCutHz(low);
                                        setHighCutHz(high);
                                    }}
                                />
                            </div>
                            <span className='w-32'>{Math.round(highCutHz / 1e4) / 100} MHz</span>
                        </div>
                    </div>
                        <div className="items-center gap-2">
                            <span className='px-2 py-0.5 text-xs rounded-md border border-gray-200 bg-white'>
                                {dataFrame?.measurement.rx && dataFrame.measurement.rx.length > 0 ? `Rx: ${dataFrame.measurement.rx.join(', ')}` : 'No Signal'}
                            </span>
                        </div>
                    </>
                )}
            </div>
        </div>)
}
