/** Synthetic-aperture RF cube: rf[tx][rx] = trace (empty if not yet acquired). */
export type TxRxRfStore = {
    numElements: number;
    rf: number[][][];
    coverage: boolean[][];
};

export function createEmptyTxRxRfStore(numElements: number): TxRxRfStore {
    const rf: number[][][] = Array.from({ length: numElements }, () =>
        Array.from({ length: numElements }, () => [])
    );
    const coverage: boolean[][] = Array.from({ length: numElements }, () =>
        new Array<boolean>(numElements).fill(false)
    );
    return { numElements, rf, coverage };
}

export function countFilledTxRxPairs(store: TxRxRfStore): number {
    let n = 0;
    for (let t = 0; t < store.numElements; t++) {
        for (let r = 0; r < store.numElements; r++) {
            if (store.coverage[t][r]) n++;
        }
    }
    return n;
}

/**
 * Assign one RF trace to all (tx, rx) combinations from measurement lists (assign_all).
 */
export function updateTxRxRfStore(
    store: TxRxRfStore,
    txChannels: number[],
    rxChannels: number[],
    data: number[]
): TxRxRfStore {
    const trace = data.slice();
    const txList = txChannels.length ? txChannels : [0];
    const rxList = rxChannels.length ? rxChannels : [0];
    const rf = store.rf.map((row) => row.map((cell) => cell.slice()));
    const coverage = store.coverage.map((row) => row.slice());

    for (const t of txList) {
        for (const r of rxList) {
            if (t < 0 || t >= store.numElements || r < 0 || r >= store.numElements) continue;
            rf[t][r] = trace;
            coverage[t][r] = true;
        }
    }
    return { ...store, rf, coverage };
}
