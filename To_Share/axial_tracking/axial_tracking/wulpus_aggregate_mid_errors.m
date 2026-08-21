function summary = wulpus_aggregate_mid_errors(err_tbl)
%WULPUS_AGGREGATE_MID_ERRORS Mean / RMSE / std of mid-checkpoint errors.
%
%   summary = wulpus_aggregate_mid_errors(err_tbl)
%
%   Filters checkpoint == "mid", then groups by:
%     tx_rx_id, metric, volume_ml, tube_position, angle_deg, track_method
%
%   Output columns:
%     group keys + n, mean_abs_err, rmse_abs_err,
%     mean_delta_err, rmse_delta_err, std_delta_err

if nargin < 1 || ~istable(err_tbl)
    error('wulpus_aggregate_mid_errors:badInput', 'err_tbl must be a table');
end

required = {'checkpoint', 'tx_rx_id', 'metric', 'abs_err', 'delta_err'};
for i = 1:numel(required)
    if ~ismember(required{i}, err_tbl.Properties.VariableNames)
        error('wulpus_aggregate_mid_errors:missingColumn', ...
            'err_tbl missing column: %s', required{i});
    end
end

% Ensure factor columns exist
err_tbl = local_ensure_col(err_tbl, 'volume_ml', nan(height(err_tbl), 1));
err_tbl = local_ensure_col(err_tbl, 'tube_position', strings(height(err_tbl), 1));
err_tbl = local_ensure_col(err_tbl, 'angle_deg', nan(height(err_tbl), 1));
err_tbl = local_ensure_col(err_tbl, 'track_method', strings(height(err_tbl), 1));

mid = err_tbl(err_tbl.checkpoint == "mid", :);
if isempty(mid)
    summary = table();
    return;
end

% Normalize types for stable grouping
mid.tube_position = string(mid.tube_position);
mid.track_method = string(mid.track_method);
mid.metric = string(mid.metric);
miss_pos = ismissing(mid.tube_position) | mid.tube_position == "<missing>";
mid.tube_position(miss_pos) = "";
miss_tm = ismissing(mid.track_method) | mid.track_method == "<missing>";
mid.track_method(miss_tm) = "";

% Build group key (angle NaN -> sentinel string for unique rows)
angle_key = strings(height(mid), 1);
for i = 1:height(mid)
    if isnan(mid.angle_deg(i))
        angle_key(i) = "NaN";
    else
        angle_key(i) = string(mid.angle_deg(i));
    end
end
vol_key = strings(height(mid), 1);
for i = 1:height(mid)
    if isnan(mid.volume_ml(i))
        vol_key(i) = "NaN";
    else
        vol_key(i) = string(mid.volume_ml(i));
    end
end

key = string(mid.tx_rx_id) + "|" + mid.metric + "|" + vol_key + "|" + ...
    mid.tube_position + "|" + angle_key + "|" + mid.track_method;
[uniq, ~, ic] = unique(key, 'stable');

n_g = numel(uniq);
tx_rx_id = zeros(n_g, 1);
metric = strings(n_g, 1);
volume_ml = nan(n_g, 1);
tube_position = strings(n_g, 1);
angle_deg = nan(n_g, 1);
track_method = strings(n_g, 1);
n = zeros(n_g, 1);
mean_abs_err = nan(n_g, 1);
rmse_abs_err = nan(n_g, 1);
mean_delta_err = nan(n_g, 1);
rmse_delta_err = nan(n_g, 1);
std_delta_err = nan(n_g, 1);

for g = 1:n_g
    rows = mid(ic == g, :);
    tx_rx_id(g) = rows.tx_rx_id(1);
    metric(g) = rows.metric(1);
    volume_ml(g) = rows.volume_ml(1);
    tube_position(g) = rows.tube_position(1);
    angle_deg(g) = rows.angle_deg(1);
    track_method(g) = rows.track_method(1);

    a = rows.abs_err;
    d = rows.delta_err;
    a = a(isfinite(a));
    d = d(isfinite(d));
    n(g) = max(numel(a), numel(d));
    if ~isempty(a)
        mean_abs_err(g) = mean(a);
        rmse_abs_err(g) = sqrt(mean(a.^2));
    end
    if ~isempty(d)
        mean_delta_err(g) = mean(d);
        rmse_delta_err(g) = sqrt(mean(d.^2));
        if numel(d) >= 2
            std_delta_err(g) = std(d);
        else
            std_delta_err(g) = 0;
        end
    end
end

summary = table( ...
    tx_rx_id, metric, volume_ml, tube_position, angle_deg, track_method, ...
    n, mean_abs_err, rmse_abs_err, mean_delta_err, rmse_delta_err, std_delta_err);
end


function tbl = local_ensure_col(tbl, name, default_values)
if ~ismember(name, tbl.Properties.VariableNames)
    tbl.(name) = default_values;
end
end
