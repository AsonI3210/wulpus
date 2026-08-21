function mat = wulpus_mid_channel_matrix(err_tbl, trial_id, metric, tracks, mid_frame)
%WULPUS_MID_CHANNEL_MATRIX Pivot mid us_delta / SNR / abs per channel for one trial.
%
%   mat = wulpus_mid_channel_matrix(err_tbl, trial_id, metric)
%   mat = wulpus_mid_channel_matrix(err_tbl, trial_id, metric, tracks, mid_frame)
%
%   Returns table columns:
%     tx_rx_id, us_delta, gt_delta, delta_err, us_abs, gt_abs, abs_err, snr
%   SNR = nanmean of four interface *_score at mid; all-NaN -> 1 (equal weight)
%   p2p / prominence / gate_snr = nanmean of those wall columns; missing -> NaN

if nargin < 3
    error('wulpus_mid_channel_matrix:missingArgs', ...
        'err_tbl, trial_id, and metric are required');
end
if nargin < 4
    tracks = [];
end
if nargin < 5
    mid_frame = [];
end

trial_id = string(trial_id);
metric = string(metric);

need = {'trial_id', 'checkpoint', 'metric', 'tx_rx_id', 'us_delta', 'gt_delta', 'delta_err'};
for i = 1:numel(need)
    if ~ismember(need{i}, err_tbl.Properties.VariableNames)
        error('wulpus_mid_channel_matrix:missingColumn', ...
            'err_tbl missing column: %s', need{i});
    end
end
has_abs = ismember('us_abs', err_tbl.Properties.VariableNames) ...
    && ismember('gt_abs', err_tbl.Properties.VariableNames);

mid = err_tbl( ...
    err_tbl.trial_id == trial_id & ...
    err_tbl.checkpoint == "mid" & ...
    err_tbl.metric == metric, :);

if isempty(mid)
    error('wulpus_mid_channel_matrix:noRows', ...
        'No mid rows for trial=%s metric=%s', trial_id, metric);
end

[tx_ids, ~, ic] = unique(mid.tx_rx_id, 'stable');
tx_ids = tx_ids(:);
n = numel(tx_ids);
us_delta = nan(n, 1);
gt_delta = nan(n, 1);
delta_err = nan(n, 1);
us_abs = nan(n, 1);
gt_abs = nan(n, 1);
abs_err = nan(n, 1);
snr = ones(n, 1);

for i = 1:n
    rows = mid(ic == i, :);
    us_delta(i) = rows.us_delta(1);
    gt_delta(i) = rows.gt_delta(1);
    delta_err(i) = rows.delta_err(1);
    if has_abs
        us_abs(i) = rows.us_abs(1);
        gt_abs(i) = rows.gt_abs(1);
        if ismember('abs_err', rows.Properties.VariableNames)
            abs_err(i) = rows.abs_err(1);
        else
            abs_err(i) = us_abs(i) - gt_abs(i);
        end
    end
end

if ~isempty(tracks)
    if isempty(mid_frame)
        error('wulpus_mid_channel_matrix:missingMidFrame', ...
            'mid_frame is required when tracks is provided');
    end
    snr = local_mean_walls(tracks, tx_ids, mid_frame, 'score', 1);
    p2p = local_mean_walls(tracks, tx_ids, mid_frame, 'p2p', NaN);
    prominence = local_mean_walls(tracks, tx_ids, mid_frame, 'prominence', NaN);
    gate_snr = local_mean_walls(tracks, tx_ids, mid_frame, 'gate_snr', NaN);
else
    p2p = nan(n, 1);
    prominence = nan(n, 1);
    gate_snr = nan(n, 1);
end

mat = table(tx_ids, us_delta, gt_delta, delta_err, us_abs, gt_abs, abs_err, ...
    snr, p2p, prominence, gate_snr, ...
    'VariableNames', { ...
        'tx_rx_id', 'us_delta', 'gt_delta', 'delta_err', ...
        'us_abs', 'gt_abs', 'abs_err', 'snr', 'p2p', 'prominence', 'gate_snr'});
end


function vals = local_mean_walls(tracks, tx_ids, mid_frame, suffix, missing_default)
roles = {'top_outer', 'top_inner', 'bottom_inner', 'bottom_outer'};
cols = cell(1, 4);
for k = 1:4
    cols{k} = [roles{k} '_' suffix];
end
has_cols = true;
for k = 1:4
    if ~ismember(cols{k}, tracks.Properties.VariableNames)
        has_cols = false;
        break;
    end
end

frame_col = 'frame';
if ~ismember('frame', tracks.Properties.VariableNames)
    if ismember('frame_index', tracks.Properties.VariableNames)
        frame_col = 'frame_index';
    else
        vals = repmat(missing_default, numel(tx_ids), 1);
        return;
    end
end

vals = repmat(missing_default, numel(tx_ids), 1);
if ~has_cols
    return;
end

for i = 1:numel(tx_ids)
    mask = tracks.tx_rx_id == tx_ids(i) & tracks.(frame_col) == mid_frame;
    rows = tracks(mask, :);
    if isempty(rows)
        continue;
    end
    wall = nan(1, 4);
    for k = 1:4
        v = rows.(cols{k})(1);
        if iscell(v)
            v = v{1};
        end
        if ~isempty(v) && isnumeric(v) && isfinite(v)
            wall(k) = double(v);
        end
    end
    m = mean(wall, 'omitnan');
    if isfinite(m)
        vals(i) = m;
    end
end
end
