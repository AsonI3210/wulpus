function wulpus_print_rx_group_tx_peaks(info, rf_matrix, varargin)
%WULPUS_PRINT_RX_GROUP_TX_PEAKS Peak TX per RX group in all_tx_per_rx stack.
%
%   wulpus_print_rx_group_tx_peaks(info, rf_matrix)
%   wulpus_print_rx_group_tx_peaks(info, rf_matrix, 'title', trial_name)
%
%   info - struct returned by wulpus_show_pulse_echo_stack (pair_mode
%          must be 'all_tx_per_rx'). For each RX group, finds the TX column
%          with maximum envelope amplitude and prints hardware channel IDs.

p = inputParser;
p.addParameter('title', '', @(s) ischar(s) || isstring(s));
p.parse(varargin{:});
header = char(p.Results.title);

if ~isfield(info, 'pair_mode') || ~strcmpi(info.pair_mode, 'all_tx_per_rx')
    warning('wulpus_print_rx_group_tx_peaks:invalidMode', ...
        'Expected info.pair_mode ''all_tx_per_rx'', got ''%s''.', info.pair_mode);
    return;
end

if isfield(info, 'n_cols_per_group') && ~isempty(info.n_cols_per_group)
    cols_per_group = info.n_cols_per_group;
else
    cols_per_group = 8;
end

n_cols = numel(info.contributor_indices);
if mod(n_cols, cols_per_group) ~= 0
    warning('wulpus_print_rx_group_tx_peaks:badLayout', ...
        'Column count %d is not divisible by cols_per_group %d.', ...
        n_cols, cols_per_group);
    return;
end

n_groups = n_cols / cols_per_group;

if ~isempty(header)
    fprintf('\n--- RX-group TX peaks: %s ---\n', header);
end

for g = 1:n_groups
    cols = (g - 1) * cols_per_group + (1:cols_per_group);
    env_peaks = zeros(1, cols_per_group);
    for k = 1:cols_per_group
        p = info.contributor_indices{cols(k)};  % [tx, rx]
        tr = rf_matrix(:, p(2), p(1));
        env_peaks(k) = max(abs(hilbert(tr)));
    end
    [~, kmax] = max(env_peaks);
    p = info.contributor_indices{cols(kmax)};
    fprintf('RX group %d (hw RX=%d): peak at hw TX=%d\n', g, p(2) - 1, p(1) - 1);
end
end
