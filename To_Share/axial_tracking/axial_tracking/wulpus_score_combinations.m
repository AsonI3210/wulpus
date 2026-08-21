function [combo_err, combo_summary, win_rate] = wulpus_score_combinations(err_tbl, tracks_cache, opts)
%WULPUS_SCORE_COMBINATIONS Batch mid-checkpoint combination scoring.
%
%   [combo_err, combo_summary, win_rate] = wulpus_score_combinations(err_tbl)
%   [combo_err, combo_summary, win_rate] = wulpus_score_combinations(err_tbl, tracks_cache)
%   [combo_err, combo_summary, win_rate] = wulpus_score_combinations(err_tbl, tracks_cache, opts)
%
%   err_tbl      - Phase C long error table (all_errors)
%   tracks_cache - optional containers.Map data_path -> struct with fields
%                  .tracks (table) and .mid_frame (double). If omitted or
%                  missing a path, SNR defaults to equal weights.
%   opts.location_center_tx - optional 0-based channel ID for fixed_location
%                  ranking. Empty -> physical midpoint (between ch 2 and 6).
%   opts.strategies - cellstr / string array of combination strategies
%                  (see wulpus_combine_channels). Empty -> all.
%
%   combo_err      - long table of strategy errors per trial x metric
%   combo_summary  - RMSE/mean of delta_err by strategy x factors
%   win_rate       - table of win fraction (candidates only) by strategy x metric

if nargin < 1 || ~istable(err_tbl)
    error('wulpus_score_combinations:badInput', 'err_tbl must be a table');
end
if nargin < 2 || isempty(tracks_cache)
    tracks_cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
end
if nargin < 3 || isempty(opts)
    opts = struct();
end
if ~isstruct(opts)
    error('wulpus_score_combinations:badOpts', 'opts must be a struct');
end
if ~isfield(opts, 'location_center_tx')
    opts.location_center_tx = [];
end
if ~isfield(opts, 'strategies')
    opts.strategies = {};
end
location_center_tx = local_location_center_tx(opts.location_center_tx);

metrics = ["od", "id", "top_thickness", "bottom_thickness"];
trial_ids = unique(string(err_tbl.trial_id), 'stable');

combo_err = table();
for t = 1:numel(trial_ids)
    tid = trial_ids(t);
    trial_rows = err_tbl(err_tbl.trial_id == tid, :);
    if isempty(trial_rows)
        continue;
    end

    factors = local_trial_factors(trial_rows(1, :));
    data_path = char(factors.data_path);
    tracks = [];
    mid_frame = [];
    if isKey(tracks_cache, data_path)
        entry = tracks_cache(data_path);
        tracks = entry.tracks;
        mid_frame = entry.mid_frame;
    end

    for m = 1:numel(metrics)
        metric = metrics(m);
        try
            mat = wulpus_mid_channel_matrix(err_tbl, tid, metric, tracks, mid_frame);
            res = wulpus_combine_channels(mat, opts);
        catch ME
            warning('wulpus_score_combinations:skip', ...
                'Skip trial=%s metric=%s: %s', tid, metric, ME.message);
            continue;
        end

        n = height(res);
        meta = table( ...
            repmat(tid, n, 1), ...
            repmat(factors.data_path, n, 1), ...
            repmat(factors.track_method, n, 1), ...
            repmat(factors.volume_ml, n, 1), ...
            repmat(factors.tube_position, n, 1), ...
            repmat(factors.angle_deg, n, 1), ...
            repmat(factors.repeat, n, 1), ...
            repmat(metric, n, 1), ...
            repmat(location_center_tx, n, 1), ...
            'VariableNames', { ...
                'trial_id', 'data_path', 'track_method', 'volume_ml', ...
                'tube_position', 'angle_deg', 'repeat', 'metric', ...
                'location_center_tx'});
        block = [meta, res];
        if isempty(combo_err)
            combo_err = block;
        else
            combo_err = [combo_err; block]; %#ok<AGROW>
        end
    end
end

combo_summary = local_aggregate_combo(combo_err);
win_rate = local_win_rate(combo_err);
end


function v = local_location_center_tx(location_center_tx)
if isempty(location_center_tx)
    v = NaN;
    return;
end
v = double(location_center_tx(1));
if ~isfinite(v)
    v = NaN;
end
end


function f = local_trial_factors(row)
f = struct();
f.data_path = string(local_get(row, 'data_path', ""));
f.track_method = string(local_get(row, 'track_method', ""));
f.volume_ml = local_get(row, 'volume_ml', NaN);
f.tube_position = string(local_get(row, 'tube_position', ""));
f.angle_deg = local_get(row, 'angle_deg', NaN);
f.repeat = local_get(row, 'repeat', NaN);
end


function v = local_get(row, name, default_value)
if ismember(name, row.Properties.VariableNames)
    v = row.(name);
    if iscell(v)
        v = v{1};
    end
else
    v = default_value;
end
end


function summary = local_aggregate_combo(combo_err)
if isempty(combo_err)
    summary = table();
    return;
end

combo_err.strategy = string(combo_err.strategy);
combo_err.metric = string(combo_err.metric);
combo_err.tube_position = string(combo_err.tube_position);
combo_err.track_method = string(combo_err.track_method);

angle_key = strings(height(combo_err), 1);
vol_key = strings(height(combo_err), 1);
for i = 1:height(combo_err)
    if isnan(combo_err.angle_deg(i))
        angle_key(i) = "NaN";
    else
        angle_key(i) = string(combo_err.angle_deg(i));
    end
    if isnan(combo_err.volume_ml(i))
        vol_key(i) = "NaN";
    else
        vol_key(i) = string(combo_err.volume_ml(i));
    end
end

key = combo_err.strategy + "|" + combo_err.metric + "|" + vol_key + "|" + ...
    combo_err.tube_position + "|" + angle_key + "|" + combo_err.track_method;
[~, ~, ic] = unique(key, 'stable');
n_g = max(ic);

strategy = strings(n_g, 1);
metric = strings(n_g, 1);
volume_ml = nan(n_g, 1);
tube_position = strings(n_g, 1);
angle_deg = nan(n_g, 1);
track_method = strings(n_g, 1);
n = zeros(n_g, 1);
mean_delta_err = nan(n_g, 1);
rmse_delta_err = nan(n_g, 1);
win_frac = nan(n_g, 1);

for g = 1:n_g
    rows = combo_err(ic == g, :);
    strategy(g) = rows.strategy(1);
    metric(g) = rows.metric(1);
    volume_ml(g) = rows.volume_ml(1);
    tube_position(g) = rows.tube_position(1);
    angle_deg(g) = rows.angle_deg(1);
    track_method(g) = rows.track_method(1);
    d = rows.delta_err;
    d = d(isfinite(d));
    n(g) = numel(d);
    if ~isempty(d)
        mean_delta_err(g) = mean(d);
        rmse_delta_err(g) = sqrt(mean(d.^2));
    end
    if ~rows.is_oracle(1)
        b = rows.beats_best_single;
        win_frac(g) = mean(double(b));
    else
        win_frac(g) = NaN;
    end
end

summary = table( ...
    strategy, metric, volume_ml, tube_position, angle_deg, track_method, ...
    n, mean_delta_err, rmse_delta_err, win_frac);
end


function win_rate = local_win_rate(combo_err)
if isempty(combo_err)
    win_rate = table();
    return;
end
cand = combo_err(~combo_err.is_oracle, :);
if isempty(cand)
    win_rate = table();
    return;
end
strategies = unique(string(cand.strategy), 'stable');
metrics = unique(string(cand.metric), 'stable');
rows = {};
r = 0;
for s = 1:numel(strategies)
    for m = 1:numel(metrics)
        block = cand(cand.strategy == strategies(s) & cand.metric == metrics(m), :);
        if isempty(block)
            continue;
        end
        r = r + 1;
        rows{r, 1} = strategies(s); %#ok<AGROW>
        rows{r, 2} = metrics(m);
        rows{r, 3} = height(block);
        rows{r, 4} = mean(double(block.beats_best_single));
    end
end
if r == 0
    win_rate = table();
    return;
end
win_rate = cell2table(rows, 'VariableNames', ...
    {'strategy', 'metric', 'n_trials', 'win_rate'});
win_rate.strategy = string(win_rate.strategy);
win_rate.metric = string(win_rate.metric);
end
