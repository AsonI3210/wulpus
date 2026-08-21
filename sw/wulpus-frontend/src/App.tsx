import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { AppHeader } from './AppHeader';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { toast } from 'react-hot-toast';
import useWebSocket from 'react-use-websocket';
import { AnalysisConfigPanel } from './AnalysisConfigPanel';
import { fetchAnalyzeConfig, postAnalyzeConfig } from './api';
import { ConfigFilesPanel } from './ConfigFilesPanel';
import { ConnectionPanel } from './ConnectionPanel';
import { Graph } from './Graph';
import { getInitialConfig } from './helper';
import { SaCampaignPanel } from './SaCampaignPanel';
import { SeriesPanel } from './SeriesPanel';
import { transducerConfig } from './transducerConfig';
import { TxRxConfigPanel } from './TxRxConfig';
import { createEmptyTxRxRfStore, updateTxRxRfStore } from './txRxRfStore';
import { USConfigPanel } from './UsConfig';
import type { DataFrame, Status, TxRxConfig, UsConfig, WulpusConfig } from './websocket-types';

export const LOCAL_KEY = 'wulpus-config-v1';
export const CHANNEL_SIZE = transducerConfig.activeRxElementIndices.length;
const SA_ELEMENT_COUNT = 8;

function App() {
  const queryClient = useQueryClient();

  const wsUrl = `${window.location.protocol === 'https:' ? 'wss' : 'ws'}://${window.location.host}/ws`;
  const { lastJsonMessage } = useWebSocket<Status[] | DataFrame>(wsUrl, {
    shouldReconnect: () => true,
  });

  const [statuses, setStatuses] = useState<Status[]>([]);
  const [dataFrames, setDataFrames] = useState<DataFrame[]>([]);
  const [selectedWulpusId, setSelectedWulpusId] = useState(0)
  const selectedDataFrame = dataFrames.find(f => f.wulpus_id === (selectedWulpusId ?? 0))

  // Derive primary status
  const primaryStatus = statuses.length > 0 ? statuses[0] : null;



  const [bmodeBuffer, setBmodeBuffer] = useState<number[][]>(Array.from({ length: CHANNEL_SIZE }, () => []));
  const [peaksPerChannel, setPeaksPerChannel] = useState<number[][]>(Array.from({ length: CHANNEL_SIZE }, () => []));
  const [txRxRfStore, setTxRxRfStore] = useState(() => createEmptyTxRxRfStore(SA_ELEMENT_COUNT));

  // WulpusConfig state
  const [txRxConfigs, setTxRxConfigs] = useState<TxRxConfig[]>(getInitialConfig().tx_rx_config);
  const [usConfig, setUsConfig] = useState<UsConfig>(getInitialConfig().us_config);

  const effectiveConfig: WulpusConfig = useMemo(() => ({
    tx_rx_config: txRxConfigs,
    us_config: {
      ...usConfig, num_txrx_configs: txRxConfigs.length,
      // ensure tx/rx bitmasks lists align in length
      tx_configs: txRxConfigs.map((c) => c.config_id),
      rx_configs: txRxConfigs.map((c) => c.config_id),
    },
  }), [txRxConfigs, usConfig]);

  const saveConfigToLocalStorage = useCallback((config: WulpusConfig) => {
    try {
      localStorage.setItem(LOCAL_KEY, JSON.stringify(config));
    } catch (e) {
      toast.error('Failed to store config in browser (localStorage)');
    }
  }, []);

  useEffect(() => {
    if (effectiveConfig) {
      saveConfigToLocalStorage(effectiveConfig)
    }
  }, [effectiveConfig, saveConfigToLocalStorage])

  useEffect(() => {
    setTxRxRfStore(createEmptyTxRxRfStore(SA_ELEMENT_COUNT));
  }, [selectedWulpusId, txRxConfigs]);

  useEffect(() => {
    if (lastJsonMessage) {
      // Check if it's a status array (array of objects with 'status' field)
      if (Array.isArray(lastJsonMessage) && (lastJsonMessage.length === 0 || (lastJsonMessage.length > 0 && 'status' in lastJsonMessage[0]))) {
        setStatuses(lastJsonMessage);
        if (!lastJsonMessage.some(s => s.wulpus_id === selectedWulpusId)) {
          setSelectedWulpusId(lastJsonMessage[0].wulpus_id ?? 0);
        }
      }
      // Check if it's a single DataFrame (has 'measurement' field)
      else if ('measurement' in lastJsonMessage) {
        const dataFrame = lastJsonMessage as DataFrame;
        const deviceId = dataFrame.wulpus_id ?? 0;
        setDataFrames(prev => {
          const newFrames = [...prev];
          const existingIndex = newFrames.findIndex(f => (f.wulpus_id ?? 0) === deviceId);
          if (existingIndex >= 0) {
            newFrames[existingIndex] = dataFrame;
          } else {
            newFrames.push(dataFrame);
          }
          return newFrames;
        });

        // If this frame is the currently selected on, update b-mode buffer, and peaks
        if (deviceId === selectedWulpusId) {
          // Update B-mode buffer for the first/primary device
          const rx_channel = dataFrame.measurement.rx;
          const tx_channel = dataFrame.measurement.tx;
          const new_data = dataFrame.measurement.data.slice();
          setBmodeBuffer(prev => {
            const next = [...prev];
            for (const channel of rx_channel) {
              if (channel >= CHANNEL_SIZE) break;
              next[channel] = new_data;
            }
            return next;
          });

          setTxRxRfStore((prev) =>
            updateTxRxRfStore(prev, tx_channel ?? [], rx_channel ?? [], new_data)
          );

          if (Array.isArray(dataFrame.peaks)) {
            setPeaksPerChannel(prev => {
              const next = [...prev];
              for (const channel of rx_channel) {
                if (channel >= CHANNEL_SIZE) break;
                next[channel] = dataFrame.peaks.slice();
              }
              return next;
            });
          }
        }
      }
    }
  }, [lastJsonMessage, selectedWulpusId]);

  const { data: analyzeConfig } = useQuery({
    queryKey: ['fetchAnalyzeConfig'],
    queryFn: fetchAnalyzeConfig,
  })
  const updateAnalyzeConfig = useMutation({
    mutationFn: postAnalyzeConfig,
    // Optimistically update to the new value
    onMutate: async (newData, context) => {
      // Cancel any outgoing refetches (so they don't overwrite our optimistic update)
      await context.client.cancelQueries({ queryKey: ['fetchAnalyzeConfig'] })
      const previousVal = context.client.getQueryData(['fetchAnalyzeConfig'])
      context.client.setQueryData(['fetchAnalyzeConfig'], () => newData)
      return { previousVal }
    },
    onError: (_err, _newTodo, onMutateResult, context) => {
      context.client.setQueryData(['fetchAnalyzeConfig'], onMutateResult?.previousVal)
    },
    onSettled: (_data, _error, _variables, _onMutateResult, _context) =>
      queryClient.invalidateQueries({ queryKey: ['fetchAnalyzeConfig'] })
  })

  return (
    <div className="min-h-screen bg-gray-50 text-gray-900">
      <AppHeader />
      <main className="mx-auto max-w-7xl px-4 sm:px-6 lg:px-8 py-3 grid grid-cols-1 lg:grid-cols-3 gap-3">
        <section className="lg:col-span-1 space-y-3">
          <div className="bg-white rounded-lg shadow">
            <ConnectionPanel effectiveConfig={effectiveConfig} status={primaryStatus} allStatuses={statuses} />
          </div>

          <div className="bg-white rounded-lg shadow">
            <SeriesPanel
              effectiveConfig={effectiveConfig}
              disabled={(primaryStatus?.status ?? 0) !== 2 || !!primaryStatus?.sa_campaign?.active}
              seriesStatus={primaryStatus?.series}
            />
          </div>

          <div className="bg-white rounded-lg shadow">
            <SaCampaignPanel
              effectiveConfig={effectiveConfig}
              disabled={(primaryStatus?.status ?? 0) !== 2 || !!primaryStatus?.series?.active}
              saCampaignStatus={primaryStatus?.sa_campaign}
            />
          </div>

          <div className="bg-white rounded-lg shadow">
            <USConfigPanel usConfig={usConfig} setUsConfig={setUsConfig} />
          </div>

          <div className="bg-white rounded-lg shadow">
            <AnalysisConfigPanel analyzeConfig={analyzeConfig} setAnalyzeConfig={updateAnalyzeConfig} />
          </div>
        </section>

        <div className="col-span-2 space-y-3">
          <div className="bg-white rounded-lg shadow">
            <div className="flex items-center gap-3 p-3">
              <h2 className="font-medium">
                Live Signal
              </h2>
              {statuses.length > 1 && (
                <select
                  className="border rounded px-2 py-1 text-sm"
                  value={selectedWulpusId}
                  onChange={(e) => {
                    const selectedId = parseInt(e.target.value);
                    setSelectedWulpusId(selectedId);
                  }}
                >
                  {statuses.map((status) => {
                    if (status.wulpus_id === undefined) return <></>
                    return (
                      <option key={status.wulpus_id} value={status.wulpus_id}>
                        Device {status.wulpus_id}
                      </option>
                    )
                  })}
                </select>
              )}
            </div>
            <Graph
              dataFrame={selectedDataFrame}
              bmodeBuffer={bmodeBuffer}
              txRxRfStore={txRxRfStore}
              peaksPerChannel={peaksPerChannel}
              usConfig={usConfig}
            />
          </div>

          <div className="bg-white rounded-lg shadow">
            <TxRxConfigPanel txRxConfigs={txRxConfigs} setTxRxConfigs={setTxRxConfigs} usConfig={usConfig} />
          </div>

          <div className="bg-white rounded-lg shadow">
            <ConfigFilesPanel
              effectiveConfig={effectiveConfig}
              applyConfig={(conf) => {
                if (conf?.tx_rx_config) setTxRxConfigs(conf.tx_rx_config);
                if (conf?.us_config) setUsConfig(conf.us_config);
              }}
            />
          </div>
        </div>
      </main>
    </div>
  )
}

export default App