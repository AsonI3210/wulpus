function [inc_long, inc_summary] = wulpus_incremental_channels(err_tbl)
%WULPUS_INCREMENTAL_CHANNELS Accuracy vs channel count (oracle-ranked aperture).
%
%   [inc_long, inc_summary] = wulpus_incremental_channels(err_tbl)
%
%   For each trial x metric at checkpoint mid:
%     Rank channels by ascending |delta_err| (best first; GT-informed ranking).
%     For k = 1..N: mean us_delta of top-k -> delta_err_k = mean - gt_delta.
%
%   inc_long     - per trial x metric x k
%   inc_summary  - RMSE of delta_err vs k, grouped by metric x volume x tube_position

if nargin < 1 || ~istable(err_tbl)
    error('wulpus_incremental_channels:badInput', 'err_tbl must be a table');
end

need = {'trial_id', 'checkpoint', 'metric', 'tx_rx_id', 'us_delta', 'gt_delta', 'delta_err'};
for i = 1:numel(need)
    if ~ismember(need{i}, err_tbl.Properties.VariableNames)
        error('wulpus_incremental_channels:missingColumn', ...
            'err_tbl missing column: %s', need{i});
    end
end

mid = err_tbl(err_tbl.checkpoint == "mid", :);
if isempty(mid)
    inc_long = table();
    inc_summary = table();
    return;
end

mid.trial_id = string(mid.trial_id);
mid.metric = string(mid.metric);
mid = local_ensure_str(mid, 'tube_position');
mid = local_ensure_str(mid, 'track_method');
mid = local_ensure_num(mid, 'volume_ml');
mid = local_ensure_num(mid, 'angle_deg');
mid = local_ensure_num(mid, 'repeat');

trial_ids = unique(mid.trial_id, 'stable');
metrics = unique(mid.metric, 'stable');

inc_long = table();
for t = 1:numel(trial_ids)
    for m = 1:numel(metrics)
        block = mid(mid.trial_id == trial_ids(t) & mid.metric == metrics(m), :);
        if isempty(block)
            continue;
        end
        % One row per channel
        [tx, ~, ic] = unique(block.tx_rx_id, 'stable');
        nch = numel(tx);
        us = nan(nch, 1);
        de = nan(nch, 1);
        gt = block.gt_delta(1);
        for c = 1:nch
            rows = block(ic == c, :);
            us(c) = rows.us_delta(1);
            de(c) = rows.delta_err(1);
        end
        finite = isfinite(de) & isfinite(us);
        if ~any(finite)
            continue;
        end
        us = us(finite);
        de = de(finite);
        [~, order] = sort(abs(de), 'ascend');
        us = us(order);

        n = numel(us);
        k = (1:n)';
        delta_err = nan(n, 1);
        for kk = 1:n
            hat = mean(us(1:kk));
            delta_err(kk) = hat - gt;
        end

        meta = table( ...
            repmat(trial_ids(t), n, 1), ...
            repmat(metrics(m), n, 1), ...
            repmat(block.volume_ml(1), n, 1), ...
            repmat(string(block.tube_position(1)), n, 1), ...
            repmat(block.angle_deg(1), n, 1), ...
            repmat(string(block.track_method(1)), n, 1), ...
            repmat(block.repeat(1), n, 1), ...
            k, delta_err, ...
            'VariableNames', { ...
                'trial_id', 'metric', 'volume_ml', 'tube_position', ...
                'angle_deg', 'track_method', 'repeat', 'k', 'delta_err'});
        if isempty(inc_long)
            inc_long = meta;
        else
            inc_long = [inc_long; meta]; %#ok<AGROW>
        end
    end
end

inc_summary = local_aggregate_incremental(inc_long);
end


function summary = local_aggregate_incremental(inc_long)
if isempty(inc_long)
    summary = table();
    return;
end
inc_long.metric = string(inc_long.metric);
inc_long.tube_position = string(inc_long.tube_position);

vol_key = strings(height(inc_long), 1);
for i = 1:height(inc_long)
    if isnan(inc_long.volume_ml(i))
        vol_key(i) = "NaN";
    else
        vol_key(i) = string(inc_long.volume_ml(i));
    end
end
key = inc_long.metric + "|" + vol_key + "|" + inc_long.tube_position + "|" + string(inc_long.k);
[~, ~, ic] = unique(key, 'stable');
n_g = max(ic);

metric = strings(n_g, 1);
volume_ml = nan(n_g, 1);
tube_position = strings(n_g, 1);
k = zeros(n_g, 1);
n = zeros(n_g, 1);
rmse_delta_err = nan(n_g, 1);
mean_abs_delta_err = nan(n_g, 1);

for g = 1:n_g
    rows = inc_long(ic == g, :);
    metric(g) = rows.metric(1);
    volume_ml(g) = rows.volume_ml(1);
    tube_position(g) = rows.tube_position(1);
    k(g) = rows.k(1);
    d = rows.delta_err;
    d = d(isfinite(d));
    n(g) = numel(d);
    if ~isempty(d)
        rmse_delta_err(g) = sqrt(mean(d.^2));
        mean_abs_delta_err(g) = mean(abs(d));
    end
end

summary = table(metric, volume_ml, tube_position, k, n, rmse_delta_err, mean_abs_delta_err);
end


function tbl = local_ensure_str(tbl, name)
if ~ismember(name, tbl.Properties.VariableNames)
    tbl.(name) = strings(height(tbl), 1);
else
    tbl.(name) = string(tbl.(name));
end
end


function tbl = local_ensure_num(tbl, name)
if ~ismember(name, tbl.Properties.VariableNames)
    tbl.(name) = nan(height(tbl), 1);
else
    tbl.(name) = double(tbl.(name));
end
end
