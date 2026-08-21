import { useState } from "react";
import { CHANNEL_SIZE } from "../App";
import type { RecordingInfo } from "../api";
import type { TxRxConfig, UsConfig } from "../websocket-types";

type ConfigSummaryProps = {
    info: RecordingInfo | null;
    loading: boolean;
    error: string | null;
};

function ReadOnlyField({ label, value }: { label: string; value: string | number }) {
    return (
        <label className="text-sm min-w-0">
            <div className="mb-1 text-gray-600">{label}</div>
            <input
                type="text"
                className="w-full border rounded px-2 py-1 bg-gray-50 text-gray-800"
                value={String(value)}
                readOnly
                title={String(value)}
            />
        </label>
    );
}

function formatSamplingFreq(hz: number): string {
    return `${hz / 1_000_000}MHz`;
}

function formatDuration(seconds: number | null): string {
    if (seconds === null || seconds === undefined) return "—";
    return `${seconds.toFixed(3)} s`;
}

function ChannelBoxes({
    label,
    values,
    color,
}: {
    label: string;
    values: number[];
    color: string;
}) {
    return (
        <div className="text-sm col-span-2 min-w-0">
            <div className="mb-1 text-gray-600">{label}</div>
            <div className="flex items-center gap-3 flex-wrap">
                <input
                    className="flex-1 min-w-0 border rounded px-2 py-1 bg-gray-50 text-gray-800"
                    value={values.join(",")}
                    readOnly
                    title={values.join(", ") || "—"}
                />
                <div className="flex gap-1">
                    {Array.from({ length: CHANNEL_SIZE }).map((_, ch) => {
                        const active = values.includes(ch);
                        const base = `h-6 w-6 rounded flex items-center justify-center text-xs ${
                            active
                                ? `${color} text-white`
                                : "bg-gray-200 text-gray-700"
                        }`;
                        return (
                            <span key={ch} className={base} title={`Channel ${ch}`}>
                                {ch}
                            </span>
                        );
                    })}
                </div>
            </div>
        </div>
    );
}

function MeasurementConfigReadonly({ usConfig }: { usConfig: UsConfig }) {
    const [showAdvanced, setShowAdvanced] = useState(false);

    return (
        <div className="p-4 space-y-3">
            <div className="flex items-center justify-between">
                <h2 className="font-medium">Measurement Config</h2>
                <button
                    type="button"
                    onClick={() => setShowAdvanced((s) => !s)}
                    className="p-0.5 gap-1 rounded flex items-center text-gray-700 bg-white hover:bg-gray-50"
                    aria-label="Toggle advanced fields"
                >
                    <span className="material-symbols-rounded">
                        {showAdvanced ? "unfold_less" : "unfold_more"}
                    </span>
                </button>
            </div>
            <div className="grid grid-cols-2 gap-3">
                <ReadOnlyField label="Num acquisitions" value={usConfig.num_acqs} />
                <ReadOnlyField label="Num samples" value={usConfig.num_samples} />
                <ReadOnlyField label="Meas period (us)" value={usConfig.meas_period} />
                <ReadOnlyField label="# Pulses" value={usConfig.num_pulses} />
                {showAdvanced && (
                    <>
                        <ReadOnlyField label="DCDC turn on (us)" value={usConfig.dcdc_turnon} />
                        <ReadOnlyField label="Trans freq (Hz)" value={usConfig.trans_freq} />
                        <ReadOnlyField label="Pulse freq (Hz)" value={usConfig.pulse_freq} />
                        <ReadOnlyField
                            label="Sampling freq"
                            value={formatSamplingFreq(usConfig.sampling_freq)}
                        />
                        <ReadOnlyField label="RX gain (dB)" value={usConfig.rx_gain} />
                        <ReadOnlyField label="Start HV-MUX RX (us)" value={usConfig.start_hvmuxrx} />
                        <ReadOnlyField label="Start PPG (us)" value={usConfig.start_ppg} />
                        <ReadOnlyField label="Turn on ADC (us)" value={usConfig.turnon_adc} />
                        <ReadOnlyField label="Start PGA bias (us)" value={usConfig.start_pgainbias} />
                        <ReadOnlyField label="Start ADC sample (us)" value={usConfig.start_adcsampl} />
                        <ReadOnlyField label="Restart capture (us)" value={usConfig.restart_capt} />
                        <ReadOnlyField label="Capture timeout (us)" value={usConfig.capt_timeout} />
                    </>
                )}
            </div>
        </div>
    );
}

function TxRxConfigReadonly({ configs }: { configs: TxRxConfig[] }) {
    return (
        <div className="p-4 space-y-3">
            <h2 className="font-medium">TX/RX Configurations</h2>
            <div className="space-y-4">
                {configs.map((cfg) => (
                    <div key={cfg.config_id} className="border rounded p-3">
                        <div className="font-medium mb-2">Config #{cfg.config_id}</div>
                        <div className="grid grid-cols-1 gap-3">
                            <ChannelBoxes
                                label={`TX channels (0-${CHANNEL_SIZE - 1})`}
                                values={cfg.tx_channels}
                                color="bg-green-500"
                            />
                            <ChannelBoxes
                                label={`RX channels (0-${CHANNEL_SIZE - 1})`}
                                values={cfg.rx_channels}
                                color="bg-blue-500"
                            />
                            <div className="flex items-center gap-2">
                                <input
                                    type="checkbox"
                                    className="h-4 w-4"
                                    checked={cfg.optimized_switching}
                                    disabled
                                    readOnly
                                />
                                <span className="text-sm text-gray-700">Optimized switching</span>
                            </div>
                        </div>
                    </div>
                ))}
            </div>
        </div>
    );
}

function RecordingSummary({ info }: { info: RecordingInfo }) {
    return (
        <div className="p-4 space-y-3">
            <h2 className="font-medium">Recording summary</h2>
            <div className="grid grid-cols-2 gap-3">
                <div className="col-span-2 min-w-0">
                    <ReadOnlyField label="Filename" value={info.filename} />
                </div>
                <ReadOnlyField label="Frames" value={info.frame_count} />
                <ReadOnlyField label="Samples per frame" value={info.num_samples} />
                <ReadOnlyField label="Duration" value={formatDuration(info.duration_s)} />
            </div>
        </div>
    );
}

export function ConfigSummary({ info, loading, error }: ConfigSummaryProps) {
    if (loading) {
        return (
            <div className="bg-white rounded-lg shadow p-4 text-gray-500 text-sm">
                Loading recording metadata…
            </div>
        );
    }

    if (error) {
        return (
            <div className="bg-white rounded-lg shadow p-4 text-red-600 text-sm">{error}</div>
        );
    }

    if (!info) {
        return (
            <>
                <div className="bg-white rounded-lg shadow">
                    <div className="p-4 space-y-3">
                        <h2 className="font-medium">Measurement Config</h2>
                        <p className="text-sm text-gray-500">
                            Load a recording to inspect acquisition settings.
                        </p>
                    </div>
                </div>
                <div className="bg-white rounded-lg shadow">
                    <div className="p-4 space-y-3">
                        <h2 className="font-medium">TX/RX Configurations</h2>
                        <p className="text-sm text-gray-500">No configuration loaded.</p>
                    </div>
                </div>
            </>
        );
    }

    return (
        <>
            <div className="bg-white rounded-lg shadow min-w-0 overflow-hidden">
                <RecordingSummary info={info} />
            </div>
            <div className="bg-white rounded-lg shadow min-w-0 overflow-hidden">
                <MeasurementConfigReadonly usConfig={info.config.us_config} />
            </div>
            <div className="bg-white rounded-lg shadow min-w-0 overflow-hidden">
                <TxRxConfigReadonly configs={info.config.tx_rx_config} />
            </div>
        </>
    );
}
