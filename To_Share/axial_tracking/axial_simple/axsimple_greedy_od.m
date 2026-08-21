function [greedy, incremental] = axsimple_greedy_od(err_tbl, rank_by)
%AXSIMPLE_GREEDY_OD Rank channels, add with simple mean, stop if worse.
%
%   [greedy, incremental] = axsimple_greedy_od(err_tbl)
%   [greedy, incremental] = axsimple_greedy_od(err_tbl, rank_by)
%
%   rank_by:
%     'delta_err'   - ascending |ΔOD error| (GT oracle; default)
%     'p2p'         - descending peak-to-second-peak
%     'prominence'  - descending relative prominence
%     'gate_snr'    - descending gate SNR
%
%   Quality ranking is GT-free. The stop rule still uses |fused ΔOD error|
%   vs GT — an analysis of whether averaging the higher-ranked channels
%   helps, not a device rule.

if nargin < 2 || isempty(rank_by)
    rank_by = 'delta_err';
end
rank_by = lower(char(string(rank_by)));
allowed = {'delta_err', 'p2p', 'prominence', 'gate_snr'};
if ~ismember(rank_by, allowed)
    error('axsimple_greedy_od:badRankBy', ...
        'rank_by must be one of: %s', strjoin(allowed, ', '));
end

scored = err_tbl(err_tbl.scored & isfinite(err_tbl.us_delta) ...
    & isfinite(err_tbl.delta_err), :);
if isempty(scored)
    error('axsimple_greedy_od:noChannels', 'No finite scored channels');
end

if strcmp(rank_by, 'delta_err')
    [~, order] = sort(abs(scored.delta_err), 'ascend');
else
    if ~ismember(rank_by, scored.Properties.VariableNames)
        error('axsimple_greedy_od:missingQuality', ...
            ['No %s column. Re-track and re-save peak gates so tracks ', ...
             'include peak-quality scores.'], rank_by);
    end
    q = double(scored.(rank_by));
    if all(~isfinite(q))
        error('axsimple_greedy_od:allNaNQuality', ...
            ['All %s values are NaN. Re-track and re-save peak gates ', ...
             '(xcorr tracks do not store p2p / prominence / gate_snr).'], ...
            rank_by);
    end
    q_sort = q;
    q_sort(~isfinite(q_sort)) = -inf;
    [~, order] = sort(q_sort, 'descend');
end
ranked = scored(order, :);
gt_d = ranked.gt_delta(1);
gt_a = ranked.gt_abs_mid(1);
n = height(ranked);

k = (1:n)';
tx_rx_id_added = ranked.tx_rx_id;
us_delta_hat = nan(n, 1);
delta_err = nan(n, 1);
us_abs_hat = nan(n, 1);
abs_err = nan(n, 1);
ids_used = strings(n, 1);
gt_delta_col = gt_d * ones(n, 1);
rank_by_col = repmat(string(rank_by), n, 1);

best_k = 1;
best_abs_d = inf;
stopped = false;
for i = 1:n
    us_delta_hat(i) = mean(ranked.us_delta(1:i));
    delta_err(i) = us_delta_hat(i) - gt_d;
    us_abs_hat(i) = mean(ranked.us_abs_mid(1:i));
    abs_err(i) = us_abs_hat(i) - gt_a;
    ids_used(i) = local_ids(ranked.tx_rx_id(1:i));
    if ~stopped && abs(delta_err(i)) <= best_abs_d + 1e-12
        best_abs_d = abs(delta_err(i));
        best_k = i;
    else
        stopped = true;
    end
end

selected = false(n, 1);
selected(1:best_k) = true;

incremental = table(k, tx_rx_id_added, us_delta_hat, gt_delta_col, ...
    delta_err, us_abs_hat, abs_err, ids_used, selected, rank_by_col, ...
    'VariableNames', { ...
        'k', 'tx_rx_id_added', 'us_delta_hat', 'gt_delta', ...
        'delta_err', 'us_abs_hat', 'abs_err', 'tx_rx_ids_used', ...
        'greedy_selected', 'rank_by'});

best_single = min(abs(scored.delta_err));
greedy = table( ...
    string(rank_by), best_k, ids_used(best_k), us_delta_hat(best_k), gt_d, ...
    delta_err(best_k), us_abs_hat(best_k), abs_err(best_k), ...
    ranked.tx_rx_id(1), best_single, ...
    abs(delta_err(best_k)) < best_single, ...
    'VariableNames', { ...
        'rank_by', 'n_channels_used', 'tx_rx_ids_used', 'us_delta_hat', ...
        'gt_delta', 'delta_err', 'us_abs_hat', 'abs_err', 'first_ranked_tx', ...
        'best_single_abs_delta_err', 'beats_best_single'});
end


function s = local_ids(ids)
ids = ids(:)';
parts = strings(numel(ids), 1);
for i = 1:numel(ids)
    parts(i) = string(ids(i));
end
s = strjoin(parts, ',');
end
