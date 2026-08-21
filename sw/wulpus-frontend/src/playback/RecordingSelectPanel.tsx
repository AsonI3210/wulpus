import { useCallback, useEffect, useMemo, useRef, useState, type KeyboardEvent } from "react";
import { toast } from "react-hot-toast";
import { getLogs } from "../api";

type RecordingSelectPanelProps = {
    loadedFilename: string | null;
    onLoad: (filename: string) => void;
};

export function RecordingSelectPanel({ loadedFilename, onLoad }: RecordingSelectPanelProps) {
    const [files, setFiles] = useState<string[]>([]);
    const [pending, setPending] = useState<string>("");
    const [query, setQuery] = useState("");
    const [isOpen, setIsOpen] = useState(false);
    const [highlightIndex, setHighlightIndex] = useState(0);
    const [isRefreshing, setIsRefreshing] = useState(false);
    const [listError, setListError] = useState<string | null>(null);

    const comboboxRef = useRef<HTMLDivElement>(null);
    const inputRef = useRef<HTMLInputElement>(null);
    const listRef = useRef<HTMLUListElement>(null);
    const pendingRef = useRef(pending);
    pendingRef.current = pending;

    const filtered = useMemo(() => {
        const q = query.trim().toLowerCase();
        if (!q) return files;
        return files.filter((f) => f.toLowerCase().includes(q));
    }, [files, query]);

    // Only block typing when there is nothing to search yet (initial empty list).
    // Background refresh must not disable the input.
    const inputDisabled = files.length === 0 && (isRefreshing || listError !== null);

    const refreshFiles = useCallback(async () => {
        setIsRefreshing(true);
        try {
            const data = await getLogs();
            setFiles(data.files);
            setListError(null);
            const currentPending = pendingRef.current;
            if (currentPending && !data.files.includes(currentPending)) {
                setPending("");
                setQuery("");
            }
            if (data.files.length === 0) {
                toast("No recordings found in measurements/");
            }
        } catch (e) {
            const msg = e instanceof Error ? e.message : String(e);
            setListError(msg);
            setFiles([]);
            toast.error(`Failed to list recordings: ${msg}`);
        } finally {
            setIsRefreshing(false);
        }
    }, []);

    useEffect(() => {
        void refreshFiles();
    }, [refreshFiles]);

    useEffect(() => {
        setHighlightIndex(0);
    }, [query, isOpen]);

    useEffect(() => {
        if (!isOpen) return;
        function handlePointerDown(e: MouseEvent) {
            if (comboboxRef.current && !comboboxRef.current.contains(e.target as Node)) {
                setIsOpen(false);
                if (pendingRef.current) setQuery(pendingRef.current);
            }
        }
        document.addEventListener("mousedown", handlePointerDown);
        return () => document.removeEventListener("mousedown", handlePointerDown);
    }, [isOpen]);

    useEffect(() => {
        if (!isOpen || !listRef.current) return;
        const item = listRef.current.children[highlightIndex] as HTMLElement | undefined;
        item?.scrollIntoView({ block: "nearest" });
    }, [highlightIndex, isOpen]);

    function selectFile(filename: string) {
        setPending(filename);
        setQuery(filename);
        setIsOpen(false);
        inputRef.current?.blur();
    }

    function clearSelection() {
        setPending("");
        setQuery("");
        setIsOpen(true);
        inputRef.current?.focus();
    }

    function handleLoad() {
        if (!pending) {
            toast.error("Select a recording first");
            return;
        }
        onLoad(pending);
        toast.success("Recording loaded");
    }

    function handleInputChange(value: string) {
        setQuery(value);
        setIsOpen(true);
        if (pending && value !== pending) {
            setPending("");
        }
    }

    function handleKeyDown(e: KeyboardEvent<HTMLInputElement>) {
        if (inputDisabled) return;

        if (e.key === "ArrowDown") {
            e.preventDefault();
            if (!isOpen) {
                setIsOpen(true);
                return;
            }
            if (filtered.length === 0) return;
            setHighlightIndex((i) => (i + 1) % filtered.length);
        } else if (e.key === "ArrowUp") {
            e.preventDefault();
            if (!isOpen) {
                setIsOpen(true);
                return;
            }
            if (filtered.length === 0) return;
            setHighlightIndex((i) => (i - 1 + filtered.length) % filtered.length);
        } else if (e.key === "Enter") {
            e.preventDefault();
            if (isOpen && filtered.length > 0) {
                selectFile(filtered[highlightIndex] ?? filtered[0]);
            }
        } else if (e.key === "Escape") {
            e.preventDefault();
            setIsOpen(false);
            if (pending) setQuery(pending);
        }
    }

    return (
        <div className="p-4 space-y-3 min-w-0">
            <div className="flex gap-2 flex-row items-center">
                <h2 className="font-medium">Recording</h2>
                <div className="grow" />
                <button
                    type="button"
                    onClick={() => void refreshFiles()}
                    title="Refresh"
                    className="p-1 bg-gray-100 hover:bg-gray-200 flex items-center rounded"
                >
                    <span className={`material-symbols-rounded ${isRefreshing ? "motion-safe:animate-spin" : ""}`}>
                        refresh
                    </span>
                </button>
            </div>

            <div className="flex flex-col space-y-2 min-w-0">
                <div ref={comboboxRef} className="relative min-w-0">
                    <div
                        className={`flex items-center gap-1 border rounded h-9 px-2 bg-white min-w-0 ${
                            inputDisabled ? "bg-gray-200" : ""
                        }`}
                    >
                        <span className="material-symbols-rounded text-gray-500 text-[20px] shrink-0 select-none">
                            search
                        </span>
                        <input
                            ref={inputRef}
                            type="text"
                            role="combobox"
                            aria-expanded={isOpen}
                            aria-controls="recording-listbox"
                            aria-autocomplete="list"
                            aria-activedescendant={
                                isOpen && filtered[highlightIndex]
                                    ? `recording-option-${highlightIndex}`
                                    : undefined
                            }
                            className="grow min-w-0 w-full h-full outline-none bg-transparent text-sm disabled:bg-transparent"
                            style={{ textOverflow: "ellipsis" }}
                            placeholder={
                                isRefreshing && files.length === 0
                                    ? "Loading recordings…"
                                    : files.length === 0
                                      ? "No recordings"
                                      : "Search recordings…"
                            }
                            value={query}
                            title={pending || query || "Search recordings"}
                            disabled={inputDisabled}
                            autoComplete="off"
                            spellCheck={false}
                            onChange={(e) => handleInputChange(e.target.value)}
                            onFocus={() => {
                                if (!inputDisabled) setIsOpen(true);
                            }}
                            onKeyDown={handleKeyDown}
                        />
                        {query && !inputDisabled && (
                            <button
                                type="button"
                                title="Clear"
                                className="p-0.5 text-gray-500 hover:text-gray-800 shrink-0 flex items-center rounded"
                                onClick={clearSelection}
                            >
                                <span className="material-symbols-rounded text-[18px]">close</span>
                            </button>
                        )}
                    </div>

                    {isOpen && !inputDisabled && files.length > 0 && (
                        <ul
                            ref={listRef}
                            id="recording-listbox"
                            role="listbox"
                            className="absolute z-20 mt-1 w-full max-h-48 overflow-y-auto border rounded bg-white shadow-md"
                        >
                            {filtered.length === 0 ? (
                                <li className="px-2 py-2 text-sm text-gray-500">No matches</li>
                            ) : (
                                filtered.map((f, i) => (
                                    <li
                                        key={f}
                                        id={`recording-option-${i}`}
                                        role="option"
                                        aria-selected={f === pending || i === highlightIndex}
                                        title={f}
                                        className={`px-2 py-1.5 text-sm font-mono cursor-pointer truncate ${
                                            i === highlightIndex
                                                ? "bg-green-100 text-green-900"
                                                : "hover:bg-gray-100"
                                        } ${f === pending ? "font-semibold" : ""}`}
                                        onMouseEnter={() => setHighlightIndex(i)}
                                        onMouseDown={(e) => {
                                            e.preventDefault();
                                            selectFile(f);
                                        }}
                                    >
                                        {f}
                                    </li>
                                ))
                            )}
                        </ul>
                    )}
                </div>

                <button
                    type="button"
                    onClick={handleLoad}
                    className="w-full bg-green-600 hover:bg-green-700 text-white rounded px-3 py-2 disabled:opacity-50 disabled:cursor-not-allowed"
                    disabled={!pending || isRefreshing}
                >
                    Replay
                </button>
            </div>

            {listError && <div className="text-xs text-red-600">{listError}</div>}
            {loadedFilename && (
                <div className="text-xs text-gray-600">
                    Loaded: <span className="font-mono break-all">{loadedFilename}</span>
                </div>
            )}
            {!loadedFilename && !listError && (
                <div className="text-xs text-gray-600">
                    Choose a ZIP, then press Replay to inspect config and scrub frames.
                </div>
            )}
        </div>
    );
}
