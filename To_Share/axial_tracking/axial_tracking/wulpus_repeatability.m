function [by_channel, by_condition] = wulpus_repeatability(err_tbl)
%WULPUS_REPEATABILITY Repeat-to-repeat spread of mid errors.
%
%   [by_channel, by_condition] = wulpus_repeatability(err_tbl)
%
%   by_channel   - std/mean/range within
%     (metric, volume_ml, tube_position, track_method, tx_rx_id) across trials/repeats
%   by_condition - std of each trial's best-single |delta_err| within
%     (metric, volume_ml, tube_position) across repeats

if nargin < 1 || ~istable(err_tbl)
    error('wulpus_repeatability:badInput', 'err_tbl must be a table');
end

need = {'checkpoint', 'metric', 'tx_rx_id', 'delta_err', 'abs_err'};
for i = 1:numel(need)
    if ~ismember(need{i}, err_tbl.Properties.VariableNames)
        error('wulpus_repeatability:missingColumn', ...
            'err_tbl missing column: %s', need{i});
    end
end

mid = err_tbl(err_tbl.checkpoint == "mid", :);
if isempty(mid)
    by_channel = table();
    by_condition = table();
    return;
end

mid.metric = string(mid.metric);
mid.trial_id = string(mid.trial_id);
mid = local_ensure_str(mid, 'tube_position');
mid = local_ensure_str(mid, 'track_method');
mid = local_ensure_num(mid, 'volume_ml');
mid = local_ensure_num(mid, 'repeat');

by_channel = local_by_channel(mid);
by_condition = local_by_condition(mid);
end


function out = local_by_channel(mid)
vol_key = local_num_key(mid.volume_ml);
key = mid.metric + "|" + vol_key + "|" + mid.tube_position + "|" + ...
    mid.track_method + "|" + string(mid.tx_rx_id);
[~, ~, ic] = unique(key, 'stable');
n_g = max(ic);

metric = strings(n_g, 1);
volume_ml = nan(n_g, 1);
tube_position = strings(n_g, 1);
track_method = strings(n_g, 1);
tx_rx_id = zeros(n_g, 1);
n_repeats = zeros(n_g, 1);
mean_delta_err = nan(n_g, 1);
std_delta_err = nan(n_g, 1);
range_delta_err = nan(n_g, 1);
std_abs_err = nan(n_g, 1);

for g = 1:n_g
    rows = mid(ic == g, :);
    % One value per trial (if duplicate mid rows, take first)
    [~, ia] = unique(rows.trial_id, 'stable');
    rows = rows(ia, :);

    metric(g) = rows.metric(1);
    volume_ml(g) = rows.volume_ml(1);
    tube_position(g) = rows.tube_position(1);
    track_method(g) = rows.track_method(1);
    tx_rx_id(g) = rows.tx_rx_id(1);

    d = rows.delta_err;
    a = rows.abs_err;
    d = d(isfinite(d));
    a = a(isfinite(a));
    n_repeats(g) = numel(d);
    if ~isempty(d)
        mean_delta_err(g) = mean(d);
        if numel(d) >= 2
            std_delta_err(g) = std(d);
        else
            std_delta_err(g) = 0;
        end
        range_delta_err(g) = max(d) - min(d);
    end
    if numel(a) >= 2
        std_abs_err(g) = std(a);
    elseif numel(a) == 1
        std_abs_err(g) = 0;
    end
end

out = table( ...
    metric, volume_ml, tube_position, track_method, tx_rx_id, ...
    n_repeats, mean_delta_err, std_delta_err, range_delta_err, std_abs_err);
end


function out = local_by_condition(mid)
% Best-single |delta_err| per trial, then std across trials in a condition
trial_ids = unique(mid.trial_id, 'stable');
metrics = unique(mid.metric, 'stable');

best_rows = table();
for t = 1:numel(trial_ids)
    for m = 1:numel(metrics)
        block = mid(mid.trial_id == trial_ids(t) & mid.metric == metrics(m), :);
        if isempty(block)
            continue;
        end
        [tx, ~, ic] = unique(block.tx_rx_id, 'stable');
        de = nan(numel(tx), 1);
        for c = 1:numel(tx)
            de(c) = block.delta_err(find(ic == c, 1, 'first'));
        end
        de = de(isfinite(de));
        if isempty(de)
            continue;
        end
        best_abs = min(abs(de));
        row = table( ...
            trial_ids(t), metrics(m), block.volume_ml(1), ...
            string(block.tube_position(1)), block.repeat(1), best_abs, ...
            'VariableNames', { ...
                'trial_id', 'metric', 'volume_ml', 'tube_position', 'repeat', ...
                'best_single_abs_delta_err'});
        if isempty(best_rows)
            best_rows = row;
        else
            best_rows = [best_rows; row]; %#ok<AGROW>
        end
    end
end

if isempty(best_rows)
    out = table();
    return;
end

vol_key = local_num_key(best_rows.volume_ml);
key = best_rows.metric + "|" + vol_key + "|" + best_rows.tube_position;
[~, ~, ic] = unique(key, 'stable');
n_g = max(ic);

metric = strings(n_g, 1);
volume_ml = nan(n_g, 1);
tube_position = strings(n_g, 1);
n_repeats = zeros(n_g, 1);
mean_best_abs_delta_err = nan(n_g, 1);
std_best_abs_delta_err = nan(n_g, 1);

for g = 1:n_g
    rows = best_rows(ic == g, :);
    metric(g) = rows.metric(1);
    volume_ml(g) = rows.volume_ml(1);
    tube_position(g) = rows.tube_position(1);
    v = rows.best_single_abs_delta_err;
    v = v(isfinite(v));
    n_repeats(g) = numel(v);
    if ~isempty(v)
        mean_best_abs_delta_err(g) = mean(v);
        if numel(v) >= 2
            std_best_abs_delta_err(g) = std(v);
        else
            std_best_abs_delta_err(g) = 0;
        end
    end
end

out = table( ...
    metric, volume_ml, tube_position, n_repeats, ...
    mean_best_abs_delta_err, std_best_abs_delta_err);
end


function key = local_num_key(v)
key = strings(numel(v), 1);
for i = 1:numel(v)
    if isnan(v(i))
        key(i) = "NaN";
    else
        key(i) = string(v(i));
    end
end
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
