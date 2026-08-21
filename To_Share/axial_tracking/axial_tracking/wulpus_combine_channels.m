function results = wulpus_combine_channels(mat, opts)
%WULPUS_COMBINE_CHANNELS Mid-checkpoint channel fusion strategies.
%
%   results = wulpus_combine_channels(mat)
%   results = wulpus_combine_channels(mat, opts)
%
%   mat columns: tx_rx_id, us_delta, gt_delta, delta_err, us_abs, gt_abs, snr
%
%   opts.location_center_tx - optional 0-based channel ID used as the
%       spatial origin for fixed_location. Empty -> physical midpoint
%       (slot 3.5, between channels 2 and 6). The channel need not be
%       present in this trial.
%   opts.strategies - cellstr / string array of strategies to run.
%       Empty -> all. Allowed:
%     simple_avg, best_snr, snr_weighted, best_p2p, best_prominence,
%     best_gate_snr, fixed_location, agreement, oracle_best
%
%   Candidate strategies (no GT in ranking weights except oracle):
%     simple_avg      - mean of all finite channels
%     best_snr        - greedy: rank by *_score (NCC or p2p)
%     snr_weighted    - same as best_snr (legacy name)
%     best_p2p        - greedy: rank by peak-to-second-peak
%     best_prominence - greedy: rank by relative prominence
%     best_gate_snr   - greedy: rank by gate SNR
%     fixed_location  - greedy: rank by physical slot vs location_center_tx
%     agreement       - greedy: rank by agreement with median of others
%     oracle_best     - single channel with smallest |delta_err| (GT upper bound)
%
%   Returns: strategy, us_delta_hat, gt_delta, delta_err, us_abs_hat, gt_abs,
%            abs_err, beats_best_single, best_single_delta_err, is_oracle,
%            n_channels_used, tx_rx_ids_used

if nargin < 1 || ~istable(mat) || height(mat) == 0
    error('wulpus_combine_channels:badMat', 'mat must be a non-empty table');
end
if nargin < 2 || isempty(opts)
    opts = struct();
end
if ~isstruct(opts)
    error('wulpus_combine_channels:badOpts', 'opts must be a struct');
end
if ~isfield(opts, 'location_center_tx')
    opts.location_center_tx = [];
end
if ~isfield(opts, 'strategies')
    opts.strategies = {};
end

x = double(mat.us_delta(:));
gt_d = double(mat.gt_delta(1));
ch_err = double(mat.delta_err(:));
snr = local_optional_col(mat, 'snr', ones(size(x)));
p2p = local_optional_col(mat, 'p2p', nan(size(x)));
prominence = local_optional_col(mat, 'prominence', nan(size(x)));
gate_snr = local_optional_col(mat, 'gate_snr', nan(size(x)));
tx = double(mat.tx_rx_id(:));

if ismember('us_abs', mat.Properties.VariableNames)
    us_abs = double(mat.us_abs(:));
else
    us_abs = nan(size(x));
end
if ismember('gt_abs', mat.Properties.VariableNames)
    gt_a = double(mat.gt_abs(1));
else
    gt_a = NaN;
end

finite_x = isfinite(x) & isfinite(us_abs);
if ~any(finite_x) && any(isfinite(x))
    % Fall back if abs missing: use delta-only finite set
    finite_x = isfinite(x);
end
if ~any(finite_x)
    error('wulpus_combine_channels:noData', 'No finite us_delta values');
end

best_single_delta_err = min(abs(ch_err(isfinite(ch_err))), [], 'omitnan');
if isempty(best_single_delta_err) || ~isfinite(best_single_delta_err)
    best_single_delta_err = NaN;
end
[~, ibest] = min(abs(ch_err), [], 'omitnan');
best_single_signed = ch_err(ibest);
if all(isfinite(us_abs)) || any(isfinite(us_abs))
    best_single_abs = us_abs(ibest) - gt_a;
else
    best_single_abs = NaN;
end

eps_agree = 1e-6;

strategies = local_requested_strategies(opts.strategies);
drop = false(numel(strategies), 1);
for i = 1:numel(strategies)
    switch strategies{i}
        case 'best_p2p'
            drop(i) = ~any(isfinite(p2p) & finite_x);
        case 'best_prominence'
            drop(i) = ~any(isfinite(prominence) & finite_x);
        case 'best_gate_snr'
            drop(i) = ~any(isfinite(gate_snr) & finite_x);
    end
    if drop(i)
        warning('wulpus_combine_channels:skipQuality', ...
            'Skipping %s: no finite peak-quality scores on this trial.', strategies{i});
    end
end
strategies = strategies(~drop);
n = numel(strategies);
if n == 0
    error('wulpus_combine_channels:noStrategies', ...
        'No strategies left to run (opts.strategies empty or all quality ranks skipped).');
end
strategy = strings(n, 1);
us_delta_hat = nan(n, 1);
gt_delta = repmat(gt_d, n, 1);
delta_err = nan(n, 1);
us_abs_hat = nan(n, 1);
gt_abs = repmat(gt_a, n, 1);
abs_err = nan(n, 1);
beats_best_single = false(n, 1);
best_single_col = repmat(best_single_signed, n, 1);
best_single_abs_col = repmat(best_single_abs, n, 1);
is_oracle = false(n, 1);
n_channels_used = zeros(n, 1);
tx_rx_ids_used = strings(n, 1);

idx_all = find(finite_x);

for i = 1:n
    sid = strategies{i};
    strategy(i) = sid;
    used_idx = [];
    switch sid
        case 'simple_avg'
            used_idx = idx_all(:)';
            is_oracle(i) = false;
        case {'best_snr', 'snr_weighted'}
            rank_score = local_rank_ready(snr, finite_x);
            used_idx = local_greedy_mean(idx_all, x, us_abs, gt_a, rank_score, true);
            is_oracle(i) = false;
        case 'best_p2p'
            rank_score = local_rank_ready(p2p, finite_x);
            used_idx = local_greedy_mean(idx_all, x, us_abs, gt_a, rank_score, true);
            is_oracle(i) = false;
        case 'best_prominence'
            rank_score = local_rank_ready(prominence, finite_x);
            used_idx = local_greedy_mean(idx_all, x, us_abs, gt_a, rank_score, true);
            is_oracle(i) = false;
        case 'best_gate_snr'
            rank_score = local_rank_ready(gate_snr, finite_x);
            used_idx = local_greedy_mean(idx_all, x, us_abs, gt_a, rank_score, true);
            is_oracle(i) = false;
        case 'fixed_location'
            % Higher score = closer in physical slot to chosen center
            center_slot = local_center_slot(opts.location_center_tx);
            ch_slot = wulpus_physical_slot(tx);
            dist = abs(ch_slot - center_slot);
            dist(~isfinite(dist)) = inf;
            rank_score = 1 ./ (1 + dist);
            rank_score(~finite_x) = -inf;
            used_idx = local_greedy_mean(idx_all, x, us_abs, gt_a, rank_score, true);
            is_oracle(i) = false;
        case 'agreement'
            rank_score = zeros(size(x));
            for c = 1:numel(x)
                if ~finite_x(c)
                    rank_score(c) = -inf;
                    continue;
                end
                mask_others = finite_x;
                mask_others(c) = false;
                others = x(mask_others);
                if isempty(others)
                    rank_score(c) = 1;
                else
                    rank_score(c) = 1 / (abs(x(c) - median(others)) + eps_agree);
                end
            end
            used_idx = local_greedy_mean(idx_all, x, us_abs, gt_a, rank_score, true);
            is_oracle(i) = false;
        case 'oracle_best'
            [~, k] = min(abs(ch_err), [], 'omitnan');
            used_idx = k;
            is_oracle(i) = true;
        otherwise
            error('wulpus_combine_channels:unknownStrategy', 'Unknown strategy %s', sid);
    end

    used_idx = used_idx(:);
    used_idx = used_idx(isfinite(used_idx) & used_idx >= 1 & used_idx <= numel(x));
    if isempty(used_idx)
        used_idx = idx_all(1);
    end

    hat_d = mean(x(used_idx));
    if all(isfinite(us_abs(used_idx)))
        hat_a = mean(us_abs(used_idx));
    else
        hat_a = NaN;
    end

    us_delta_hat(i) = hat_d;
    delta_err(i) = hat_d - gt_d;
    us_abs_hat(i) = hat_a;
    abs_err(i) = hat_a - gt_a;
    n_channels_used(i) = numel(used_idx);
    tx_rx_ids_used(i) = local_ids_string(tx(used_idx));

    if is_oracle(i)
        beats_best_single(i) = false;
    else
        beats_best_single(i) = isfinite(delta_err(i)) && isfinite(best_single_delta_err) ...
            && abs(delta_err(i)) < best_single_delta_err;
    end
end

results = table( ...
    strategy, us_delta_hat, gt_delta, delta_err, us_abs_hat, gt_abs, abs_err, ...
    beats_best_single, best_single_col, best_single_abs_col, is_oracle, ...
    n_channels_used, tx_rx_ids_used, ...
    'VariableNames', { ...
        'strategy', 'us_delta_hat', 'gt_delta', 'delta_err', 'us_abs_hat', 'gt_abs', ...
        'abs_err', 'beats_best_single', 'best_single_delta_err', 'best_single_abs_err', ...
        'is_oracle', 'n_channels_used', 'tx_rx_ids_used'});
end


function used = local_greedy_mean(idx_all, x, us_abs, gt_abs, rank_score, descend)
% Rank idx_all by rank_score, greedily grow with simple mean, stop when |abs_err| worsens.
idx_all = idx_all(:);
scores = rank_score(idx_all);
if descend
    [~, ord] = sort(scores, 'descend');
else
    [~, ord] = sort(scores, 'ascend');
end
order = idx_all(ord);

used = order(1);
best_abs = abs(mean(us_abs(used)) - gt_abs);
if ~isfinite(best_abs)
    % Cannot evaluate abs stop -> use all ranked channels
    used = order;
    return;
end

for k = 2:numel(order)
    cand = order(1:k);
    ae = abs(mean(us_abs(cand)) - gt_abs);
    if ~isfinite(ae) || ae > best_abs + 1e-12
        break;
    end
    used = cand;
    best_abs = ae;
end
end


function s = local_ids_string(ids)
ids = ids(:)';
parts = strings(numel(ids), 1);
for i = 1:numel(ids)
    parts(i) = string(ids(i));
end
s = strjoin(parts, ',');
end


function center_slot = local_center_slot(location_center_tx)
% Empty / non-finite -> physical midpoint (between ch 2 and 6).
if isempty(location_center_tx)
    center_slot = 3.5;
    return;
end
center_tx = double(location_center_tx(1));
if ~isfinite(center_tx)
    center_slot = 3.5;
    return;
end
center_slot = wulpus_physical_slot(center_tx);
if ~isfinite(center_slot)
    error('wulpus_combine_channels:badCenter', ...
        'location_center_tx=%g is not a known physical channel', center_tx);
end
end


function names = local_all_strategies()
names = { ...
    'simple_avg', ...
    'best_snr', ...
    'snr_weighted', ...
    'best_p2p', ...
    'best_prominence', ...
    'best_gate_snr', ...
    'fixed_location', ...
    'agreement', ...
    'oracle_best'};
end


function strategies = local_requested_strategies(requested)
allowed = local_all_strategies();
if isempty(requested)
    strategies = allowed;
    return;
end
if isstring(requested)
    requested = cellstr(requested);
end
if ischar(requested)
    requested = {requested};
end
if ~iscell(requested)
    error('wulpus_combine_channels:badStrategies', ...
        'opts.strategies must be a cellstr or string array');
end
strategies = cell(0, 1);
seen = false(1, numel(allowed));
for i = 1:numel(requested)
    sid = lower(strtrim(char(string(requested{i}))));
    if isempty(sid)
        continue;
    end
    hit = find(strcmp(allowed, sid), 1);
    if isempty(hit)
        error('wulpus_combine_channels:unknownStrategy', ...
            'Unknown strategy ''%s''. Allowed: %s', sid, strjoin(allowed, ', '));
    end
    if ~seen(hit)
        strategies{end+1, 1} = allowed{hit}; %#ok<AGROW>
        seen(hit) = true;
    end
end
if isempty(strategies)
    error('wulpus_combine_channels:noStrategies', ...
        'opts.strategies did not name any known strategy');
end
end


function col = local_optional_col(mat, name, default_value)
if ismember(name, mat.Properties.VariableNames)
    col = double(mat.(name)(:));
else
    col = default_value(:);
end
if numel(col) ~= height(mat)
    col = default_value(:);
    if numel(col) ~= height(mat)
        col = repmat(default_value(1), height(mat), 1);
    end
end
end


function rank_score = local_rank_ready(raw, finite_x)
rank_score = double(raw(:));
rank_score(~isfinite(rank_score)) = -inf;
rank_score(~finite_x) = -inf;
end
