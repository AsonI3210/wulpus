import { useEffect, useState } from "react";
import { getRecordingInfo, type RecordingInfo } from "../api";
import { ConfigSummary } from "./ConfigSummary";
import { FrameViewer } from "./FrameViewer";
import { RecordingSelectPanel } from "./RecordingSelectPanel";

export function OfflineViewer() {
    const [loadedFilename, setLoadedFilename] = useState<string | null>(null);
    const [info, setInfo] = useState<RecordingInfo | null>(null);
    const [infoLoading, setInfoLoading] = useState(false);
    const [infoError, setInfoError] = useState<string | null>(null);

    useEffect(() => {
        if (!loadedFilename) {
            setInfo(null);
            setInfoError(null);
            return;
        }

        let cancelled = false;
        setInfoLoading(true);
        setInfoError(null);
        getRecordingInfo(loadedFilename)
            .then((data) => {
                if (!cancelled) setInfo(data);
            })
            .catch((e) => {
                if (!cancelled) {
                    setInfo(null);
                    setInfoError(String(e));
                }
            })
            .finally(() => {
                if (!cancelled) setInfoLoading(false);
            });

        return () => {
            cancelled = true;
        };
    }, [loadedFilename]);

    return (
        <div className="grid grid-cols-1 lg:grid-cols-3 gap-3">
            <section className="lg:col-span-1 space-y-3 min-w-0">
                <div className="bg-white rounded-lg shadow min-w-0 overflow-visible relative z-10">
                    <RecordingSelectPanel
                        loadedFilename={loadedFilename}
                        onLoad={setLoadedFilename}
                    />
                </div>

                <ConfigSummary info={info} loading={infoLoading} error={infoError} />
            </section>

            <div className="lg:col-span-2 space-y-3 min-w-0">
                <div className="bg-white rounded-lg shadow">
                    <div className="flex items-center gap-3 p-3 min-w-0">
                        <h2 className="font-medium shrink-0">Recorded signal</h2>
                        {info && (
                            <span className="text-sm text-gray-500 font-mono truncate">
                                {info.frame_count} frames · {info.num_samples} samples
                            </span>
                        )}
                    </div>
                    <div className="px-3 pb-3">
                        <FrameViewer filename={loadedFilename} info={info} />
                    </div>
                </div>
            </div>
        </div>
    );
}
