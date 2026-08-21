function result = axsimple_run_trial(data_path, opts)
%AXSIMPLE_RUN_TRIAL Run the parallel track on one gated+checkpointed trial.
%
%   result = axsimple_run_trial(data_path)
%   result = axsimple_run_trial(data_path, opts)
%
%   opts fields (all optional):
%     track_method   - 'peak', 'xcorr', or '' (auto)
%     trial_id       - output folder name (default: path stem)
%     volume_ml      - override checkpoints.volume_ml
%     params         - axsimple_gt_params() override
%     out_root       - parent of per-trial folders (default: matlab_bmode/out_simple)
%     make_plots     - default true
%     show_outputs   - open the trial output folder (default true)
%     rank_by        - 'delta_err' (default) | 'p2p' | 'prominence' | 'gate_snr'

if nargin < 1 || isempty(data_path)
    error('axsimple_run_trial:missingPath', 'data_path is required');
end
if nargin < 2 || isempty(opts)
    opts = struct();
end

paths = axsimple_setup();
data_path = local_resolve_data_path(char(string(data_path)), paths.matlab_bmode);
if ~(isfile(data_path) || isfolder(data_path))
    error('axsimple_run_trial:badPath', 'data_path not found: %s', data_path);
end

track_method = local_opt_str(opts, 'track_method', '');
trial_id = local_opt_str(opts, 'trial_id', '');
if isempty(trial_id)
    trial_id = local_trial_id(data_path);
end
if isfield(opts, 'params') && ~isempty(opts.params)
    params = opts.params;
else
    params = axsimple_gt_params();
end
out_root = local_opt_str(opts, 'out_root', paths.out_root);
make_plots = local_opt_flag(opts, 'make_plots', true);
show_outputs = local_opt_flag(opts, 'show_outputs', true);
rank_by = local_opt_str(opts, 'rank_by', 'delta_err');

[gates, tracks, gate_paths] = wulpus_load_gates(data_path, track_method); %#ok<ASGLU>
[checkpoints, cp_path] = wulpus_load_checkpoints(data_path);

V_ml = NaN;
if isfield(opts, 'volume_ml') && ~isempty(opts.volume_ml) && isfinite(opts.volume_ml)
    V_ml = double(opts.volume_ml);
elseif isfield(checkpoints, 'volume_ml') && ~isempty(checkpoints.volume_ml)
    V_ml = double(checkpoints.volume_ml);
end
if ~isfinite(V_ml)
    error('axsimple_run_trial:missingVolume', ...
        'volume_ml missing from checkpoints; set opts.volume_ml');
end

out_dir = fullfile(out_root, trial_id);
fig_dir = fullfile(out_dir, 'figures');
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

%% Step 0 — which channels actually have OD at start/mid/end
[coverage, od] = axsimple_extract_od(tracks, checkpoints);

%% Step 2 numbers (needed for Step 1 comparison)
err_tbl = axsimple_score_od(od, V_ml, params);
err_tbl = axsimple_attach_quality(err_tbl, tracks, checkpoints.mid_frame);
if ~strcmp(rank_by, 'delta_err')
    q = nan(height(err_tbl), 1);
    if ismember(rank_by, err_tbl.Properties.VariableNames)
        q = double(err_tbl.(rank_by));
    end
    q_scored = q(err_tbl.scored);
    if isempty(q_scored) || all(~isfinite(q_scored))
        axsimple_backfill_peak_quality(data_path);
        [~, tracks, gate_paths] = wulpus_load_gates(data_path, track_method); %#ok<ASGLU>
        err_tbl = axsimple_score_od(od, V_ml, params);
        err_tbl = axsimple_attach_quality(err_tbl, tracks, checkpoints.mid_frame);
    end
end

%% Step 1 — model prediction vs this trial's US expansions
[pred, warn_msg] = axsimple_gt_check(err_tbl, V_ml, params);

%% Step 3 — simple average of finite channels
avg_tbl = axsimple_average(err_tbl);

%% Step 5 — greedy (rank_by; stop still uses |fused ΔOD error|)
[greedy, incremental] = axsimple_greedy_od(err_tbl, rank_by);

writetable(coverage, fullfile(out_dir, 'coverage.csv'));
writetable(pred, fullfile(out_dir, 'gt_prediction.csv'));
writetable(err_tbl, fullfile(out_dir, 'channel_od_errors.csv'));
writetable(avg_tbl, fullfile(out_dir, 'simple_average.csv'));
writetable(greedy, fullfile(out_dir, 'greedy_od.csv'));
writetable(incremental, fullfile(out_dir, 'greedy_incremental.csv'));

fig_paths = strings(0, 1);
if make_plots
    fig_paths = axsimple_plot_trial(err_tbl, pred, avg_tbl, incremental, fig_dir);
end

fprintf('\n=== axial_simple: %s ===\n', trial_id);
fprintf('data:     %s\n', data_path);
fprintf('V_ml:     %.3g    l = %.3f m\n', V_ml, params.l_m);
fprintf('frames:   start=%g  mid=%g  end=%g\n', ...
    checkpoints.start_frame, checkpoints.mid_frame, checkpoints.end_frame);
fprintf('channels: %d in tracks, %d scored (finite start+mid OD)\n', ...
    height(coverage), nnz(coverage.scored));
missing = coverage.tx_rx_id(~coverage.scored);
if ~isempty(missing)
    fprintf('skipped:  tx_rx_id [%s] (missing start and/or mid OD)\n', ...
        strjoin(string(missing), ', '));
end

fprintf('\nStep 1  GT ΔOD = %.3f mm   US median ΔOD = %.3f mm  [%s]\n', ...
    pred.gt_delta_od(1), pred.us_delta_median(1), local_ok(pred.plausible(1)));
if ~isempty(warn_msg)
    fprintf('         WARNING: %s\n', warn_msg);
end

fprintf('\nStep 2  per-channel ΔOD error:\n');
step2_cols = {'tx_rx_id', 'us_delta', 'gt_delta', 'delta_err'};
for name = ["p2p", "prominence", "gate_snr"]
    if ismember(char(name), err_tbl.Properties.VariableNames)
        step2_cols{end+1} = char(name); %#ok<AGROW>
    end
end
disp(err_tbl(err_tbl.scored, step2_cols));

fprintf('Step 3  simple average ΔOD = %.3f mm   error = %.3f mm   vs best single |err| = %.3f mm\n', ...
    avg_tbl.us_delta_hat(1), avg_tbl.delta_err(1), avg_tbl.best_single_abs_delta_err(1));
fprintf('Step 5  rank_by=%s  greedy k=%g  channels [%s]  error = %.3f mm\n', ...
    char(string(greedy.rank_by(1))), greedy.n_channels_used(1), ...
    greedy.tx_rx_ids_used(1), greedy.delta_err(1));
fprintf('\nWrote %s\n', out_dir);

if show_outputs
    axsimple_open(string(out_dir));
end

result = struct();
result.trial_id = trial_id;
result.data_path = data_path;
result.volume_ml = V_ml;
result.params = params;
result.checkpoints_path = cp_path;
result.gates_path = gate_paths.gates;
result.tracks_path = gate_paths.tracks;
result.out_dir = out_dir;
result.coverage = coverage;
result.gt_prediction = pred;
result.channel_od_errors = err_tbl;
result.simple_average = avg_tbl;
result.greedy = greedy;
result.greedy_incremental = incremental;
result.fig_paths = fig_paths;
result.warn_msg = warn_msg;
end


function p = local_resolve_data_path(data_path, matlab_bmode)
if isempty(data_path)
    p = data_path;
    return;
end
if isfile(data_path) || isfolder(data_path)
    p = data_path;
    return;
end
cand = fullfile(matlab_bmode, data_path);
if isfile(cand) || isfolder(cand)
    p = cand;
    return;
end
p = data_path;
end


function id = local_trial_id(data_path)
[~, name, ext] = fileparts(data_path);
if strcmpi(ext, '.zip')
    id = name;
elseif isfolder(data_path)
    [~, id] = fileparts(data_path);
else
    id = name;
end
if isempty(id)
    id = 'trial';
end
end


function s = local_opt_str(opts, field_name, default_value)
s = default_value;
if isfield(opts, field_name) && ~isempty(opts.(field_name))
    s = char(string(opts.(field_name)));
end
end


function f = local_opt_flag(opts, field_name, default_value)
f = default_value;
if isfield(opts, field_name) && ~isempty(opts.(field_name))
    f = logical(opts.(field_name));
end
end


function s = local_ok(tf)
if tf
    s = 'plausible';
else
    s = 'CHECK MODEL';
end
end
