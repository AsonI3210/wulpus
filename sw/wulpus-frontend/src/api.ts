// Simple API client for the FastAPI backend

import type { WulpusConfig } from "./websocket-types";

export type ConnectResponse = { ok: string } | { [key: string]: string };

export type ConnectionType = 'serial' | 'ble';
export type ConnectionOption = {
    device: string;           // e.g. COM5 or BLE MAC/address
    description: string;      // human-friendly label
    type: ConnectionType;     // 'serial' | 'ble'
};


export type AnalysisConfig = {
    spacers: { "thickness": number, "note"?: string, "speedOfSound": number }[]
    peakConsistency: number,
    peakThreshold: number,
    peakHistory: number,
    nMaxPeaks: number,
    upsamplingFactor: number,
};

// Use Vite proxy in dev to avoid CORS; see vite.config.ts
export const BASE_URL = "/api";

export async function getBTHConnections(): Promise<ConnectionOption[]> {
    const res = await fetch(`${BASE_URL}/connections`);
    if (!res.ok) throw new Error(`GET /connections failed: ${res.status}`);
    const data = await res.json();

    if (Array.isArray(data)) {
        // Handle new multi-device format: [{ wulpus_id?, options: [{ device, description, type }] }, ...]
        // or old format: [{ device, description, type }, ...]
        const allItems: ConnectionOption[] = [];

        for (const item of data) {
            if (item && typeof item === 'object') {
                // New format with options array
                if ('options' in item && Array.isArray(item.options)) {
                    const deviceId = item.wulpus_id ?? 0;
                    const devicePrefix = deviceId > 0 ? `[${deviceId}] ` : '';

                    for (const option of item.options) {
                        const obj = option as Partial<ConnectionOption> & Record<string, unknown>;
                        const rawType = String(obj.type ?? '');
                        const t = rawType === 'ble' || rawType.endsWith('.BLE') ? 'ble'
                            : rawType === 'serial' || rawType.endsWith('.SERIAL') ? 'serial'
                            : 'serial';
                        allItems.push({
                            device: String(obj.device ?? ''),
                            description: devicePrefix + String(obj.description ?? obj.device ?? ''),
                            type: t,
                        } as ConnectionOption);
                    }
                } else {
                    // Old format - direct device object
                    const obj = item as Partial<ConnectionOption> & Record<string, unknown>;
                    const rawType = String(obj.type ?? '');
                    const t = rawType === 'ble' || rawType.endsWith('.BLE') ? 'ble'
                        : rawType === 'serial' || rawType.endsWith('.SERIAL') ? 'serial'
                        : 'serial';
                    allItems.push({
                        device: String(obj.device ?? ''),
                        description: String(obj.description ?? obj.device ?? ''),
                        type: t,
                    } as ConnectionOption);
                }
            }
        }

        const uniqueItems = Array.from(new Map(allItems.map(i => [i.device, i])).values());
        return uniqueItems;
    }
    return [];
}

export async function postConnect(conDev: string): Promise<void> {
    const res = await fetch(`${BASE_URL}/connect`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ con_dev: conDev }),
    });
    if (!res.ok) throw new Error(`POST /connect failed: ${res.status}`);
}

export async function postDisconnect(conDev?: string): Promise<void> {
    let res: Response
    if (!conDev) {
        res = await fetch(`${BASE_URL}/disconnect/all`, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
        });
    } else {
        res = await fetch(`${BASE_URL}/disconnect`, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ con_dev: conDev }),
        });
    }
    if (!res.ok) throw new Error(`POST /disconnect failed: ${res.status}`);
}

export async function postStart(config: WulpusConfig): Promise<ConnectResponse> {
    const res = await fetch(`${BASE_URL}/start`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(config),
    });
    if (!res.ok) {
        let message = `${res.status}`;
        try {
            const errorData = await res.json();
            message += ` (${errorData.detail[0]?.msg ?? JSON.stringify(errorData)})`;
        }
        catch { /* empty */ }
        throw new Error(message)
    };
    return res.json();
}

export async function postStop(): Promise<ConnectResponse> {
    const res = await fetch(`${BASE_URL}/stop`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
    });
    if (!res.ok) throw new Error(`POST /stop failed: ${res.status}`);
    return res.json();
}

export async function postActivateMock(): Promise<void> {
    const res = await fetch(`${BASE_URL}/activate-mock`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
    });
    if (!res.ok) throw new Error(`POST /activate-mock failed: ${res.status}`);
}

export async function deactivateMock(): Promise<ConnectResponse> {
    const res = await fetch(`${BASE_URL}/deactivate-mock`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
    });
    if (!res.ok) throw new Error(`POST /deactivate-mock failed: ${res.status}`);
    return res.json();
}

export async function replayFile(filename: string): Promise<void> {
    const res = await fetch(`${BASE_URL}/replay/${encodeURIComponent(filename)}`, {
        method: 'POST',
        headers: { "Content-Type": "application/json" },
    });
    if (!res.ok) throw new Error(await res.text());
}

export type LogSessionInfo = {
    id: string;
    zip_count: number;
};

export type LogsListResponse = {
    files: string[];
    sessions: LogSessionInfo[];
};

export async function getLogs(): Promise<LogsListResponse> {
    const res = await fetch(`${BASE_URL}/logs`);
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export function logBundleUrl(sessionId: string): string {
    return `${BASE_URL}/logs/bundle/${encodeURIComponent(sessionId)}`;
}

export function logSidecarsUrl(filename: string): string {
    return `${BASE_URL}/logs/${encodeURIComponent(filename)}/sidecars`;
}

export async function startSaCampaign(
    baseConfig: WulpusConfig,
    intervalSeconds: number
): Promise<{ ok: boolean; session_id: string }> {
    const res = await fetch(`${BASE_URL}/sa-campaign/start`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ base_config: baseConfig, interval_seconds: intervalSeconds }),
    });
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export async function stopSaCampaign(): Promise<void> {
    const res = await fetch(`${BASE_URL}/sa-campaign/stop`, { method: 'POST' });
    if (!res.ok) throw new Error(await res.text());
}

export function StatusLabel(s?: number) {
    switch (s) {
        case 0: return 'NOT_CONNECTED';
        case 1: return 'CONNECTING';
        case 2: return 'READY';
        case 3: return 'RUNNING';
        case 9: return 'ERROR';
        default: return String(s ?? '—');
    }
}

export async function startSeries(intervalSeconds: number, config: WulpusConfig, number: number) {
    const res = await fetch(`${BASE_URL}/series/start`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
            interval_seconds: intervalSeconds,
            config,
            number
        })
    });
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export async function stopSeries() {
    const res = await fetch(`${BASE_URL}/series/stop`, { method: 'POST' });
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export async function postAnalyzeConfig(config: AnalysisConfig): Promise<ConnectResponse> {
    const res = await fetch(`${BASE_URL}/analyzeConfig`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(config),
    });
    if (!res.ok) throw new Error(`POST /analyzeConfig failed: ${res.status}`);
    return res.json();
}

export async function fetchAnalyzeConfig(): Promise<AnalysisConfig> {
    const res = await fetch(`${BASE_URL}/analyzeConfig`);
    if (!res.ok) throw new Error(`GET /analyzeConfig failed: ${res.status}`);
    return res.json();
}

export type RecordingInfo = {
    filename: string;
    frame_count: number;
    num_samples: number;
    t_start_us: number | null;
    t_end_us: number | null;
    duration_s: number | null;
    config: WulpusConfig;
    tx_rx_ids?: number[];
    channel_frame_counts?: Record<string, number>;
};

export type RecordingFrame = {
    index: number;
    aq_number: number;
    tx_rx_id: number;
    tx: number[];
    rx: number[];
    timestamp_us: number;
    samples: number[];
    global_index?: number | null;
};

export async function getRecordingInfo(filename: string): Promise<RecordingInfo> {
    const res = await fetch(`${BASE_URL}/recordings/${encodeURIComponent(filename)}/info`);
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export async function getRecordingFrame(
    filename: string,
    index: number,
    txRxId?: number | null,
): Promise<RecordingFrame> {
    const qs =
        txRxId === null || txRxId === undefined
            ? ""
            : `?tx_rx_id=${encodeURIComponent(String(txRxId))}`;
    const res = await fetch(
        `${BASE_URL}/recordings/${encodeURIComponent(filename)}/frames/${index}${qs}`,
    );
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export type TrackSignalSource = "raw" | "filtered" | "envelope";
export type TrackFilterMethod = "bandpass" | "matched";
export type TrackMethod = "peak" | "xcorr";
export type GateInterfaceRole = "top_outer" | "top_inner" | "bottom_inner" | "bottom_outer";

export const GATE_INTERFACE_ROLES: GateInterfaceRole[] = [
    "top_outer",
    "top_inner",
    "bottom_inner",
    "bottom_outer",
];

export type TrackPeakRequest = {
    seed_frame: number;
    seed_start: number;
    seed_end: number;
    search_radius: number;
    min_sample?: number;
    max_sample?: number | null;
    low_cut_hz?: number;
    high_cut_hz?: number;
    signal_source?: TrackSignalSource;
    filter_method?: TrackFilterMethod;
    pulse_freq?: number;
    num_pulses?: number;
    track_method?: TrackMethod;
    tx_rx_id?: number | null;
};

export type TrackPeakResult = {
    seed_frame: number;
    peaks: (number | null)[];
    scores?: (number | null)[] | null;
    scores_p2p?: (number | null)[] | null;
    scores_prominence?: (number | null)[] | null;
    scores_gate_snr?: (number | null)[] | null;
};

export async function trackRecordingPeak(
    filename: string,
    body: TrackPeakRequest,
): Promise<TrackPeakResult> {
    const res = await fetch(
        `${BASE_URL}/recordings/${encodeURIComponent(filename)}/track`,
        {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(body),
        },
    );
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export type GateInterfacePayload = {
    role: GateInterfaceRole;
    enabled: boolean;
    seed_start: number;
    seed_end: number;
    search_radius: number;
    min_sample: number;
    max_sample: number | null;
    seed_frame: number;
    manually_adjusted: boolean;
    signal_source: TrackSignalSource;
    peaks: (number | null)[] | null;
    scores: (number | null)[] | null;
    scores_p2p?: (number | null)[] | null;
    scores_prominence?: (number | null)[] | null;
    scores_gate_snr?: (number | null)[] | null;
};

export type GateChannelPayload = {
    tx_rx_id: number;
    interfaces: GateInterfacePayload[];
};

export type SaveGatesRequest = {
    sampling_freq_hz: number;
    sound_speed_mps: number;
    track_method: TrackMethod;
    filter_method: TrackFilterMethod;
    signal_source: TrackSignalSource;
    low_cut_hz?: number | null;
    high_cut_hz?: number | null;
    channels: GateChannelPayload[];
};

export type SaveGatesResult = {
    gates_path: string;
    tracks_path: string;
};

export type LoadGatesResult = {
    gates: {
        schema_version: number;
        recording: string;
        sampling_freq_hz: number;
        sound_speed_mps: number;
        track_method: TrackMethod;
        filter_method: TrackFilterMethod;
        signal_source: TrackSignalSource;
        low_cut_hz?: number | null;
        high_cut_hz?: number | null;
        channels: Array<{
            tx_rx_id: number;
            interfaces: Array<{
                role: GateInterfaceRole;
                enabled: boolean;
                seed_start: number;
                seed_end: number;
                search_radius: number;
                min_sample: number;
                max_sample: number | null;
                seed_frame: number;
                manually_adjusted: boolean;
                signal_source?: TrackSignalSource;
            }>;
        }>;
    };
    tracks: Array<Record<string, unknown>>;
};

export async function saveRecordingGates(
    filename: string,
    body: SaveGatesRequest,
): Promise<SaveGatesResult> {
    const res = await fetch(
        `${BASE_URL}/recordings/${encodeURIComponent(filename)}/gates/save`,
        {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(body),
        },
    );
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export type GateMethodsResult = {
    available_methods: TrackMethod[];
};

export async function listRecordingGateMethods(
    filename: string,
): Promise<GateMethodsResult> {
    const res = await fetch(
        `${BASE_URL}/recordings/${encodeURIComponent(filename)}/gates/methods`,
    );
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export async function loadRecordingGates(
    filename: string,
    trackMethod?: TrackMethod | null,
): Promise<LoadGatesResult> {
    const qs =
        trackMethod == null
            ? ""
            : `?track_method=${encodeURIComponent(trackMethod)}`;
    const res = await fetch(
        `${BASE_URL}/recordings/${encodeURIComponent(filename)}/gates${qs}`,
    );
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export type TubePosition = "center" | "end_A" | "end_B";

export type SaveCheckpointsRequest = {
    start_frame: number;
    mid_frame: number;
    end_frame: number;
    volume_ml?: number | null;
    angle_deg?: number | null;
    repeat?: number | null;
    tube_position?: TubePosition | null;
    notes?: string;
};

export type SaveCheckpointsResult = {
    checkpoints_path: string;
};

export type LoadCheckpointsResult = {
    checkpoints: {
        schema_version: number;
        recording: string;
        start_frame: number;
        mid_frame: number;
        end_frame: number;
        volume_ml?: number | null;
        angle_deg?: number | null;
        repeat?: number | null;
        tube_position?: TubePosition | null;
        notes?: string;
    };
};

export async function saveRecordingCheckpoints(
    filename: string,
    body: SaveCheckpointsRequest,
): Promise<SaveCheckpointsResult> {
    const res = await fetch(
        `${BASE_URL}/recordings/${encodeURIComponent(filename)}/checkpoints/save`,
        {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(body),
        },
    );
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}

export async function loadRecordingCheckpoints(
    filename: string,
): Promise<LoadCheckpointsResult> {
    const res = await fetch(
        `${BASE_URL}/recordings/${encodeURIComponent(filename)}/checkpoints`,
    );
    if (!res.ok) throw new Error(await res.text());
    return res.json();
}