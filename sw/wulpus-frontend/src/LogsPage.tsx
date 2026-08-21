import { useEffect, useState } from 'react';
import { useNavigate } from "react-router";
import { AppHeader } from './AppHeader';
import { BASE_URL, getLogs, logBundleUrl, logSidecarsUrl, replayFile, type LogSessionInfo } from './api';

export function LogsPage() {
    const [files, setFiles] = useState<string[] | null>(null);
    const [sessions, setSessions] = useState<LogSessionInfo[] | null>(null);
    const [error, setError] = useState<string | null>(null);
    const navigate = useNavigate();

    useEffect(() => {
        let cancelled = false;
        getLogs()
            .then((data) => {
                if (!cancelled) {
                    setFiles(data.files);
                    setSessions(data.sessions);
                }
            })
            .catch((e) => { if (!cancelled) setError(String(e)); });
        return () => { cancelled = true; };
    }, []);

    const handleReplay = (filename: string) => {
        replayFile(filename)
            .then(() => {
                navigate("/");
            })
            .catch((e) => {
                setError(String(e));
            });
    };

    return (
        <div className="min-h-screen bg-gray-50 text-gray-900">
            <AppHeader />
            <main className="mx-auto max-w-5xl px-4 sm:px-6 lg:px-8 py-6 space-y-4">
                <header>
                    <h1 className="text-2xl font-semibold">Recorded logs</h1>
                    <p className="text-sm text-gray-600 mt-1">
                        Download logs or use Replay to stream a recording through the live dashboard.
                    </p>
                </header>

                <div className="bg-white rounded-lg shadow">
                    <div className="p-4 space-y-6">
                        {error && (
                            <div className="text-red-600">{error}</div>
                        )}

                        <section>
                            <h2 className="text-lg font-medium mb-2">SA sessions</h2>
                            <p className="text-sm text-gray-600 mb-3">
                                64-pair campaigns are saved as folders. Download all ZIPs in one archive for MATLAB.
                            </p>
                            {sessions === null ? (
                                <div className="text-gray-500">Loading…</div>
                            ) : sessions.length === 0 ? (
                                <div className="text-gray-500">No SA sessions found.</div>
                            ) : (
                                <ul className="divide-y divide-gray-200">
                                    {sessions.map((s) => (
                                        <li key={s.id} className="flex items-center gap-3 py-2">
                                            <span className="font-mono text-sm break-all grow">
                                                {s.id} ({s.zip_count} ZIP{s.zip_count === 1 ? '' : 's'})
                                            </span>
                                            <a
                                                className="inline-flex items-center gap-2 rounded-md bg-emerald-600 text-white text-sm px-3 py-1.5 hover:bg-emerald-700"
                                                href={logBundleUrl(s.id)}
                                                download
                                            >
                                                Download all
                                            </a>
                                        </li>
                                    ))}
                                </ul>
                            )}
                        </section>

                        <section>
                            <h2 className="text-lg font-medium mb-2">Individual logs</h2>
                            {files === null ? (
                                <div className="text-gray-500">Loading…</div>
                            ) : files.length === 0 ? (
                                <div className="text-gray-500">No loose log files found.</div>
                            ) : (
                                <ul className="divide-y divide-gray-200">
                                    {files.map((f) => (
                                        <li key={f} className="flex items-center gap-3 py-2">
                                            <span className="font-mono text-sm break-all grow">{f}</span>
                                            <button
                                                className="inline-flex items-center gap-2 rounded-md bg-blue-600 text-white text-sm px-3 py-1.5 hover:bg-blue-700"
                                                onClick={() => handleReplay(f)}
                                            >
                                                Replay
                                            </button>
                                            <a
                                                className="inline-flex items-center gap-2 rounded-md bg-gray-600 text-white text-sm px-3 py-1.5 hover:bg-gray-700"
                                                href={`${BASE_URL.replace('/api', '')}/logs/${encodeURIComponent(f)}`}
                                                download
                                            >
                                                Download
                                            </a>
                                            <a
                                                className="inline-flex items-center gap-2 rounded-md bg-emerald-700 text-white text-sm px-3 py-1.5 hover:bg-emerald-800"
                                                href={logSidecarsUrl(f)}
                                                download
                                                title="Download ZIP plus gate/track sidecar files"
                                            >
                                                Sidecars
                                            </a>
                                        </li>
                                    ))}
                                </ul>
                            )}
                        </section>
                    </div>
                </div>
            </main>
        </div>
    );
}
