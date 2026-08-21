function result = chloc_run(opts)
%CHLOC_RUN Batch first-wall depth profiles + min-depth vs fixed-channel score.
%
%   result = chloc_run()
%   result = chloc_run(opts)
%
%   opts fields (all optional):
%     data_root, trial_select, track_method, depth_frame ('start'| 'mid'| 'end')
%     fixed_tx, params, out_root, make_plots, show_outputs

if nargin < 1 || isempty(opts)
    opts = struct();
end

paths = chloc_setup();
data_root = local_opt_str(opts, 'data_root', '');
if isempty(data_root)
    data_root = paths.data_dir;
end
out_root = local_opt_str(opts, 'out_root', paths.out_root);
track_method = local_opt_str(opts, 'track_method', '');
depth_frame = lower(local_opt_str(opts, 'depth_frame', 'start'));
if ~ismember(depth_frame, {'start', 'mid', 'end'})
    error('chloc_run:badFrame', ...
        'depth_frame must be ''start'', ''mid'', or ''end'', got: %s', depth_frame);
end
fixed_tx = local_opt_num(opts, 'fixed_tx', 4);
make_plots = local_opt_flag(opts, 'make_plots', true);
show_outputs = local_opt_flag(opts, 'show_outputs', true);
if isfield(opts, 'params') && ~isempty(opts.params)
    params = opts.params;
else
    params = axsimple_gt_params();
end
if isfield(opts, 'trial_select')
    trial_select = opts.trial_select;
else
    trial_select = '';
end

if ~isfolder(out_root)
    mkdir(out_root);
end
fig_dir = fullfile(out_root, 'figures');
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

[manifest, trial_select] = wulpus_resolve_trial_list( ...
    data_root, trial_select, '', out_root); %#ok<ASGLU>
if height(manifest) == 0
    error('chloc_run:noTrials', ...
        'No trials found. Put gated+checkpointed folders under %s', data_root);
end

depth_long = table();
fail_lines = {};
n_ok = 0;
n_fail = 0;
n_amp = 0;

for i = 1:height(manifest)
    trial_id = char(manifest.trial_id(i));
    data_path = char(manifest.data_path(i));
    method = char(manifest.track_method(i));
    if isempty(method)
        method = track_method;
    end

    try
        rows = local_one_trial(data_path, trial_id, method, depth_frame, ...
            params, manifest, i);
        if isempty(depth_long)
            depth_long = rows;
        else
            depth_long = [depth_long; rows]; %#ok<AGROW>
        end
        n_ok = n_ok + 1;
        if any(isfinite(rows.amp))
            n_amp = n_amp + 1;
        end
        fprintf('  OK  %s  (%d channels, V=%.3g)\n', ...
            trial_id, height(rows), rows.volume_ml(1));
    catch ME
        n_fail = n_fail + 1;
        msg = sprintf('FAIL %s | %s | %s', trial_id, data_path, ME.message);
        fprintf('  %s\n', msg);
        fail_lines{end+1} = msg; %#ok<AGROW>
    end
end

if n_ok == 0
    fail_path = fullfile(out_root, 'batch_failures.txt');
    local_write_lines(fail_path, fail_lines);
    error('chloc_run:allFailed', 'No trials succeeded. See %s', fail_path);
end

if ~isempty(fail_lines)
    local_write_lines(fullfile(out_root, 'batch_failures.txt'), fail_lines);
end

long_path = fullfile(out_root, 'depth_long.csv');
writetable(depth_long, long_path);

summary = chloc_predict(depth_long, fixed_tx);
sum_path = fullfile(out_root, 'min_depth_summary.csv');
writetable(summary, sum_path);

fig_paths = strings(0, 1);
if make_plots
    fig_paths = chloc_plot(depth_long, summary, out_root);
end

local_print_headline(summary, fixed_tx, depth_frame, n_ok, n_fail, n_amp, out_root);

if show_outputs
    chloc_open(string(out_root));
end

result = struct();
result.depth_long = depth_long;
result.summary = summary;
result.out_root = out_root;
result.fig_paths = fig_paths;
result.n_ok = n_ok;
result.n_fail = n_fail;
result.depth_frame = depth_frame;
result.fixed_tx = fixed_tx;
end


function rows = local_one_trial(data_path, trial_id, track_method, depth_frame, ...
    params, manifest, irow)

[gates, tracks] = wulpus_load_gates(data_path, track_method);
[checkpoints, ~] = wulpus_load_checkpoints(data_path);

V_ml = local_manifest_num(manifest, irow, 'volume_ml');
if ~isfinite(V_ml) && isfield(checkpoints, 'volume_ml') && ~isempty(checkpoints.volume_ml)
    V_ml = double(checkpoints.volume_ml);
end
checkpoints.volume_ml = V_ml;

pos = local_manifest_str(manifest, irow, 'tube_position');
if isempty(pos) && isfield(checkpoints, 'tube_position') && ~isempty(checkpoints.tube_position)
    pos = strtrim(char(string(checkpoints.tube_position)));
    if strcmpi(pos, 'null') || strcmpi(pos, 'none')
        pos = '';
    end
end

depth_tbl = chloc_extract_depth(tracks, checkpoints, gates);
err_tbl = chloc_attach_delta_err(tracks, checkpoints, params);

depth_col = ['depth_' depth_frame '_mm'];
sample_col = ['sample_' depth_frame];
n = height(depth_tbl);
depth_mm = nan(n, 1);
sample = nan(n, 1);
if ismember(depth_col, depth_tbl.Properties.VariableNames)
    depth_mm = double(depth_tbl.(depth_col));
end
if ismember(sample_col, depth_tbl.Properties.VariableNames)
    sample = double(depth_tbl.(sample_col));
end
depth_tbl.depth_mm = depth_mm;
depth_tbl.sample = sample;

frame_index = NaN;
switch depth_frame
    case 'start'
        frame_index = checkpoints.start_frame;
    case 'mid'
        frame_index = checkpoints.mid_frame;
    case 'end'
        frame_index = checkpoints.end_frame;
end
amp_tbl = chloc_extract_amp(data_path, depth_tbl, gates, frame_index);

rows = depth_tbl;
rows.delta_err = nan(n, 1);
rows.scored = false(n, 1);
rows.amp = nan(n, 1);
if ~isempty(err_tbl)
    [tf, loc] = ismember(double(rows.tx_rx_id), double(err_tbl.tx_rx_id));
    rows.delta_err(tf) = err_tbl.delta_err(loc(tf));
    if ismember('scored', err_tbl.Properties.VariableNames)
        rows.scored(tf) = logical(err_tbl.scored(loc(tf)));
    end
end
if ~isempty(amp_tbl)
    [tf, loc] = ismember(double(rows.tx_rx_id), double(amp_tbl.tx_rx_id));
    rows.amp(tf) = amp_tbl.amp(loc(tf));
end

rows.trial_id = repmat(string(trial_id), n, 1);
rows.data_path = repmat(string(data_path), n, 1);
rows.depth_frame = repmat(string(depth_frame), n, 1);
rows.volume_ml = repmat(V_ml, n, 1);
rows.tube_position = repmat(string(pos), n, 1);

% Stable column order for the CSV
keep = { ...
    'trial_id', 'data_path', 'depth_frame', 'volume_ml', 'tube_position', ...
    'tx_rx_id', 'physical_slot', ...
    'sample_start', 'sample_mid', 'sample_end', 'sample', ...
    'depth_start_mm', 'depth_mid_mm', 'depth_end_mm', 'depth_mm', ...
    'delta_err', 'scored', 'amp'};
present = keep(ismember(keep, rows.Properties.VariableNames));
rows = rows(:, present);
end


function local_print_headline(summary, fixed_tx, depth_frame, n_ok, n_fail, n_amp, out_root)
fprintf('\n=== channel_localize ===\n');
fprintf('depth_frame: %s    fixed_tx: %g (slot %g)\n', ...
    depth_frame, fixed_tx, wulpus_physical_slot(fixed_tx));
fprintf('trials:      %d ok, %d failed    amplitude: %d trial(s) with RF\n', ...
    n_ok, n_fail, n_amp);

n = height(summary);
compared = summary(isfinite(summary.min_depth_abs_delta_err) ...
    & isfinite(summary.fixed_abs_delta_err), :);
k = 0;
if ~isempty(compared)
    k = nnz(compared.beats_fixed);
end
n_cmp = height(compared);
fprintf('\nMin-depth channel vs always using tx_rx_id=%g:\n', fixed_tx);
if n_cmp > 0
    fprintf('  min-depth beat fixed on %d/%d trials\n', k, n_cmp);
    fprintf('  mean |delta OD error|  min-depth = %.4f mm   fixed = %.4f mm\n', ...
        mean(compared.min_depth_abs_delta_err), ...
        mean(compared.fixed_abs_delta_err));
else
    fprintf('  no trials with finite Δ-error on both min-depth and fixed channels\n');
end

fprintf('\nPer-trial min-depth channel:\n');
for i = 1:n
    fprintf('  %-28s  tx=%g  slot=%g  depth=%.3f mm', ...
        char(summary.trial_id(i)), summary.min_depth_tx(i), ...
        summary.min_depth_slot(i), summary.min_depth_mm(i));
    if isfinite(summary.min_depth_abs_delta_err(i))
        fprintf('  |err|=%.3f', summary.min_depth_abs_delta_err(i));
    end
    if summary.beats_fixed(i)
        fprintf('  beats fixed');
    end
    fprintf('\n');
end
fprintf('\nWrote %s\n', out_root);
end


function local_write_lines(path, lines)
fid = fopen(path, 'w');
if fid < 0
    return;
end
fprintf(fid, '%s\n', lines{:});
fclose(fid);
end


function s = local_opt_str(opts, field_name, default_value)
s = default_value;
if isfield(opts, field_name) && ~isempty(opts.(field_name))
    s = char(string(opts.(field_name)));
end
end


function v = local_opt_num(opts, field_name, default_value)
v = default_value;
if isfield(opts, field_name) && ~isempty(opts.(field_name))
    v = double(opts.(field_name)(1));
end
end


function f = local_opt_flag(opts, field_name, default_value)
f = default_value;
if isfield(opts, field_name) && ~isempty(opts.(field_name))
    f = logical(opts.(field_name));
end
end


function v = local_manifest_num(manifest, irow, name)
v = NaN;
if istable(manifest) && ismember(name, manifest.Properties.VariableNames)
    v = double(manifest.(name)(irow));
end
end


function s = local_manifest_str(manifest, irow, name)
s = '';
if istable(manifest) && ismember(name, manifest.Properties.VariableNames)
    s = strtrim(char(string(manifest.(name)(irow))));
    if strcmpi(s, 'null') || strcmpi(s, 'none')
        s = '';
    end
end
end
