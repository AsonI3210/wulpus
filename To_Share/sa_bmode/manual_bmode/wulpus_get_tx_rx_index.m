function [t, r] = wulpus_get_tx_rx_index(tx_val, rx_val)
%WULPUS_GET_TX_RX_INDEX Scalar 0-based tx/rx from table cell or array.
if iscell(tx_val)
    tx_val = tx_val{1};
end
if iscell(rx_val)
    rx_val = rx_val{1};
end
if isnumeric(tx_val) && ~isscalar(tx_val)
    tx_val = tx_val(1);
end
if isnumeric(rx_val) && ~isscalar(rx_val)
    rx_val = rx_val(1);
end
t = double(tx_val) + 1;
r = double(rx_val) + 1;
end
