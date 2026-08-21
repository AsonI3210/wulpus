%% Launcher: full Phase C -> D -> E pipeline.
% Default: auto-discover complete trials under data/
% (gates + tracks + checkpoints). Metadata comes from checkpoints.json
% (volume_ml, tube_position, angle_deg, repeat).
%
% Set trial_select to a data/ folder name to run one trial, e.g.
%   trial_select = 'Aug11-12ml_towards_4';
% Leave blank to run all discovered trials.
% Optional: set manifest_path to a CSV to override discovery.

%% --- User settings ---
data_root = '';           % blank -> data/
trial_select = 'Aug11-17mlStraight_3';        % blank -> all; or 'Aug11-12ml_towards_4'
manifest_path = '';       % optional CSV; do NOT put a folder name here
out_dir = '';             % blank -> out/
make_plots = true;
show_outputs = true;      % open CSVs + leave figure windows visible
location_center_tx = 4;  % blank -> physical midpoint (between ch 2 and 6)
% location_center_tx = 4;  % left end
% location_center_tx = 6;  % near geometric middle
% location_center_tx = 0;  % right end

% combo_strategies = {
%     'simple_avg'
%     'best_snr'           % *_score: NCC on xcorr, p2p on peak
%     'best_p2p'
%     'best_prominence'
%     'best_gate_snr'
%     'fixed_location'
%     'agreement'
%     'oracle_best'
%     % 'snr_weighted'     % same greedy as best_snr
%     };

% Combination strategies for this run (comment out rows you do not want).
combo_strategies = {
    'best_p2p'
    'best_prominence'
    'best_gate_snr'
    'fixed_location'
    'agreement'
    'oracle_best'
    };

%% --- Resolve packages ---
axial_dir = fileparts(which('wulpus_score_trial'));
if isempty(axial_dir)
    this_dir = fileparts(mfilename('fullpath'));
    if isempty(this_dir)
        this_dir = pwd;
    end
    axial_dir = fullfile(this_dir, 'axial_tracking');
end
if ~isfolder(axial_dir)
    error('run_phase2_all:missingPackage', ...
        'Could not find axial_tracking/. cd to To_Share/axial_tracking/ before running.');
end
addpath(axial_dir);
paths = wulpus_axial_paths(fileparts(axial_dir));
if isfolder(paths.playback_dir)
    addpath(paths.playback_dir);
end
if isfield(paths, 'axial_simple_dir') && isfolder(paths.axial_simple_dir)
    addpath(paths.axial_simple_dir);
end

if isempty(data_root)
    data_root = fullfile(paths.data_dir, 'data');
end
if isempty(out_dir)
    out_dir = fullfile(paths.data_dir, 'out');
end
if ~isfolder(out_dir)
    mkdir(out_dir);
end
fig_dir = fullfile(out_dir, 'figures');
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

params = wulpus_tube_gt_params();

%% ===== Resolve trial list =====
[manifest, trial_select] = wulpus_resolve_trial_list( ...
    data_root, trial_select, manifest_path, out_dir); %#ok<ASGLU>
if height(manifest) == 0
    error('run_phase2_all:noTrials', ...
        'No trials found. Put gated+checkpointed folders under %s', data_root);
end

%% ===== Phase C: batch =====
fprintf('\n=== Phase C: batch scoring ===\n');
fail_lines = {};
all_errors = table();
n_ok = 0;
n_fail = 0;

for i = 1:height(manifest)
    trial_id = char(manifest.trial_id(i));
    data_path = char(manifest.data_path(i));
    track_method = char(manifest.track_method(i));

    trial_meta = struct();
    trial_meta.trial_id = trial_id;
    trial_meta.tube_position = char(manifest.tube_position(i));
    if isfinite(manifest.volume_ml(i))
        trial_meta.volume_ml = manifest.volume_ml(i);
    end
    if isfinite(manifest.angle_deg(i))
        trial_meta.angle_deg = manifest.angle_deg(i);
    end
    if isfinite(manifest.repeat(i))
        trial_meta.repeat = manifest.repeat(i);
    end

    try
        if ~(isfile(data_path) || isfolder(data_path))
            error('run_phase2_all:missingData', 'data_path not found: %s', data_path);
        end
        [err_tbl, ~, meta] = wulpus_score_trial( ...
            data_path, track_method, params, trial_meta); %#ok<ASGLU>
        if isempty(all_errors)
            all_errors = err_tbl;
        else
            all_errors = [all_errors; err_tbl]; %#ok<AGROW>
        end
        n_ok = n_ok + 1;
        fprintf('  OK  %s (%s, V=%.3g, pos=%s)\n', ...
            trial_id, meta.track_method, meta.volume_ml, meta.tube_position);
    catch ME
        n_fail = n_fail + 1;
        msg = sprintf('FAIL %s | %s | %s', trial_id, data_path, ME.message);
        fprintf('  %s\n', msg);
        fail_lines{end+1} = msg; %#ok<AGROW>
    end
end

if n_ok == 0
    fail_path = fullfile(out_dir, 'batch_failures.txt');
    fid = fopen(fail_path, 'w');
    if fid >= 0
        fprintf(fid, '%s\n', fail_lines{:});
        fclose(fid);
    end
    error('run_phase2_all:allFailed', 'No trials succeeded. See %s', fail_path);
end

all_path = fullfile(out_dir, 'all_errors.csv');
mid_path = fullfile(out_dir, 'mid_error_summary.csv');
writetable(all_errors, all_path);
mid_summary = wulpus_aggregate_mid_errors(all_errors);
writetable(mid_summary, mid_path);
if ~isempty(fail_lines)
    fid = fopen(fullfile(out_dir, 'batch_failures.txt'), 'w');
    if fid >= 0
        fprintf(fid, '%s\n', fail_lines{:});
        fclose(fid);
    end
end
fprintf('Phase C done (%d ok, %d fail). Wrote %s\n', n_ok, n_fail, all_path);

%% ===== Phase D: combinations =====
fprintf('\n=== Phase D: combinations ===\n');
tracks_cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
if ismember('data_path', all_errors.Properties.VariableNames)
    uniq_paths = unique(string(all_errors.data_path), 'stable');
    for i = 1:numel(uniq_paths)
        p = char(uniq_paths(i));
        if isempty(p) || ~(isfile(p) || isfolder(p))
            continue;
        end
        try
            tracks_cache(p) = wulpus_load_tracks_for_snr(p);
        catch ME
            fprintf('  tracks skip %s: %s\n', p, ME.message);
        end
    end
end

combo_opts = struct();
combo_opts.location_center_tx = location_center_tx;
combo_opts.strategies = combo_strategies;
[combo_err, combo_summary, win_rate] = wulpus_score_combinations( ...
    all_errors, tracks_cache, combo_opts);
combo_path = fullfile(out_dir, 'combination_errors.csv');
combo_sum_path = fullfile(out_dir, 'combination_summary.csv');
win_path = fullfile(out_dir, 'combination_win_rates.csv');
writetable(combo_err, combo_path);
writetable(combo_summary, combo_sum_path);
writetable(win_rate, win_path);
fprintf('Win rates:\n');
disp(win_rate);

if make_plots
    wulpus_plot_phase2(all_errors, combo_err, win_rate, fig_dir, params);
end
fprintf('Phase D done.\n');

%% ===== Phase E: extras =====
fprintf('\n=== Phase E: extras ===\n');
[inc_long, inc_summary] = wulpus_incremental_channels(all_errors);
[by_channel, by_condition] = wulpus_repeatability(all_errors);
inc_long_path = fullfile(out_dir, 'incremental_long.csv');
inc_sum_path = fullfile(out_dir, 'incremental_summary.csv');
rep_ch_path = fullfile(out_dir, 'repeatability_by_channel.csv');
rep_sum_path = fullfile(out_dir, 'repeatability_summary.csv');
writetable(inc_long, inc_long_path);
writetable(inc_summary, inc_sum_path);
writetable(by_channel, rep_ch_path);
writetable(by_condition, rep_sum_path);

if make_plots
    wulpus_plot_phase2e(inc_long, inc_summary, by_channel, fig_dir);
    wulpus_plot_gt_model(params, fig_dir);
end

fprintf('Phase E done.\n');
fprintf('\nAll outputs under: %s\n', out_dir);
fprintf('Figures under:     %s\n', fig_dir);

if show_outputs
    wulpus_open_outputs([ ...
        string(all_path), string(mid_path), string(combo_path), ...
        string(combo_sum_path), string(win_path), ...
        string(inc_sum_path), string(rep_sum_path), string(fig_dir)]);
end
