import { useEffect, useMemo, useState } from 'react';
import { toast } from 'react-hot-toast';
import { startSaCampaign, stopSaCampaign } from './api';
import {
    defaultSaCampaignIntervalSeconds,
    estimateSaCampaignWallSeconds,
    SA_PAIR_COUNT,
} from './saPresets';
import type { SaCampaignStatus, WulpusConfig } from './websocket-types';
import { NumberField } from './Fields';

export function SaCampaignPanel(props: {
    effectiveConfig: WulpusConfig;
    disabled?: boolean;
    saCampaignStatus?: SaCampaignStatus;
}) {
    const { effectiveConfig, disabled, saCampaignStatus } = props;
    const [intervalSeconds, setIntervalSeconds] = useState(() =>
        defaultSaCampaignIntervalSeconds(effectiveConfig.us_config)
    );

    useEffect(() => {
        if (!saCampaignStatus?.active) {
            setIntervalSeconds(defaultSaCampaignIntervalSeconds(effectiveConfig.us_config));
        }
    }, [effectiveConfig.us_config, saCampaignStatus?.active]);

    const status: SaCampaignStatus = saCampaignStatus ?? {
        active: false,
        session_id: '',
        interval_seconds: intervalSeconds,
        progress_count: 0,
        total_pairs: SA_PAIR_COUNT,
    };

    const wallEstimateMin = useMemo(
        () => (estimateSaCampaignWallSeconds(effectiveConfig.us_config, intervalSeconds) / 60).toFixed(1),
        [effectiveConfig.us_config, intervalSeconds]
    );

    async function handleStart() {
        try {
            const res = await startSaCampaign(effectiveConfig, intervalSeconds);
            toast.success(`SA campaign started (${res.session_id})`);
        } catch (e: unknown) {
            const msg = e instanceof Error ? e.message : String(e);
            toast.error(msg);
        }
    }

    async function handleStop() {
        try {
            await stopSaCampaign();
            toast('SA campaign stopped');
        } catch (e: unknown) {
            const msg = e instanceof Error ? e.message : String(e);
            toast.error(msg);
        }
    }

    const progressLabel = status.active
        ? `Progress: ${status.progress_count} / ${status.total_pairs}`
        : null;

    const pairLabel =
        status.active && status.current_tx !== undefined && status.current_rx !== undefined
            ? `Last pair: TX ${status.current_tx}, RX ${status.current_rx}`
            : null;

    return (
        <div className="p-4 space-y-2">
            <h2 className="font-medium">SA 64-pair campaign</h2>
            <p className="text-xs text-gray-600">
                Runs {SA_PAIR_COUNT} measurements (one TX/RX pair each), saves ZIPs into a session folder.
                Est. total time ~{wallEstimateMin} min at this interval.
            </p>

            {status.error && (
                <div className="text-sm text-red-600">{status.error}</div>
            )}

            {status.active && status.session_id && (
                <div className="text-xs text-gray-600 font-mono break-all">
                    Session: {status.session_id}
                </div>
            )}

            {progressLabel && <div className="text-xs text-gray-600">{progressLabel}</div>}
            {pairLabel && <div className="text-xs text-gray-600">{pairLabel}</div>}

            {!status.active && (
                <>
                    <NumberField
                        label="Interval (seconds)"
                        value={intervalSeconds}
                        onChange={(v) => setIntervalSeconds(Math.max(1, Math.round(v)))}
                    />
                    <button
                        onClick={handleStart}
                        disabled={disabled}
                        className="bg-emerald-600 hover:bg-emerald-700 text-white rounded px-3 py-2 text-sm disabled:opacity-50"
                    >
                        Run SA campaign (64 ZIPs)
                    </button>
                </>
            )}

            {status.active && (
                <button
                    onClick={handleStop}
                    className="bg-red-600 hover:bg-red-700 text-white rounded px-3 py-2 text-sm"
                >
                    Stop campaign
                </button>
            )}
        </div>
    );
}
