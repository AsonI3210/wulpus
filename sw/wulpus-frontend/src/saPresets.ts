import type { TxRxConfig, UsConfig, WulpusConfig } from './websocket-types';

export const SA_ELEMENT_COUNT = 8;
export const SA_PAIR_COUNT = SA_ELEMENT_COUNT * SA_ELEMENT_COUNT;

export function buildSa64PairList(): { tx: number; rx: number }[] {
  const pairs: { tx: number; rx: number }[] = [];
  for (let k = 0; k < SA_PAIR_COUNT; k++) {
    pairs.push({ tx: Math.floor(k / SA_ELEMENT_COUNT), rx: k % SA_ELEMENT_COUNT });
  }
  return pairs;
}

export function buildSaPairConfig(tx: number, rx: number, baseUs: UsConfig): WulpusConfig {
  const txRx: TxRxConfig = {
    config_id: 0,
    tx_channels: [tx],
    rx_channels: [rx],
    optimized_switching: true,
  };
  return {
    tx_rx_config: [txRx],
    us_config: {
      ...baseUs,
      num_txrx_configs: 1,
      tx_configs: [0],
      rx_configs: [0],
    },
  };
}

/** Rough single-measurement duration (seconds), matches backend estimate. */
export function estimateMeasurementDurationSeconds(us: UsConfig): number {
  return (us.num_acqs * us.meas_period) / 1e6;
}

export function defaultSaCampaignIntervalSeconds(us: UsConfig): number {
  const est = estimateMeasurementDurationSeconds(us);
  return Math.max(5, Math.ceil(est * 1.2));
}

export function estimateSaCampaignWallSeconds(us: UsConfig, intervalSeconds: number): number {
  const perStep = estimateMeasurementDurationSeconds(us) + intervalSeconds + 2.5;
  return SA_PAIR_COUNT * perStep;
}
