function slot = wulpus_physical_slot(tx_rx_id)
%WULPUS_PHYSICAL_SLOT Map hardware channel ID to left-to-right probe slot.
%
%   slot = wulpus_physical_slot(tx_rx_id)
%
%   Physical order left to right (0-based channel IDs), same as
%   wulpus_element_positions:
%     4  3  5  2  6  1  7  0
%   slot (0..7):
%     0  1  2  3  4  5  6  7
%
%   Unknown IDs return NaN. Geometric probe midpoint is slot 3.5
%   (between channels 2 and 6).

tx_rx_id = double(tx_rx_id);
slot = nan(size(tx_rx_id));

% 0-based channel IDs, left -> right
lateral_order = [4, 3, 5, 2, 6, 1, 7, 0];
for k = 1:numel(lateral_order)
    slot(tx_rx_id == lateral_order(k)) = k - 1;
end
end
