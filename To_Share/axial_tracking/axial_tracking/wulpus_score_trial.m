function [err_tbl, extracted, meta] = wulpus_score_trial(data_path, track_method, params, trial_meta)
%WULPUS_SCORE_TRIAL Load gates+checkpoints, extract, score vs tube GT model.
%
%   [err_tbl, extracted, meta] = wulpus_score_trial(data_path)
%   [err_tbl, extracted, meta] = wulpus_score_trial(data_path, track_method)
%   [err_tbl, extracted, meta] = wulpus_score_trial(data_path, track_method, params)
%   [err_tbl, extracted, meta] = wulpus_score_trial(data_path, track_method, params, trial_meta)
%
%   track_method: 'peak', 'xcorr', or '' (auto-detect via wulpus_load_gates).
%   trial_meta fields (all optional): trial_id, volume_ml, tube_position,
%     angle_deg, repeat
%
%   err_tbl gains leading columns:
%     trial_id, data_path, track_method, volume_ml, tube_position, angle_deg, repeat

if nargin < 1 || isempty(data_path)
    error('wulpus_score_trial:missingPath', 'data_path is required');
end
if nargin < 2 || isempty(track_method)
    track_method = '';
end
if nargin < 3 || isempty(params)
    params = wulpus_tube_gt_params();
end
if nargin < 4 || isempty(trial_meta)
    trial_meta = struct();
end

track_method = char(string(track_method));
[gates, tracks, gate_paths] = wulpus_load_gates(data_path, track_method);
[checkpoints, cp_path] = wulpus_load_checkpoints(data_path);

resolved_method = local_resolve_track_method(track_method, gates, gate_paths.gates);
volume_ml = local_resolve_volume(checkpoints, trial_meta);
tube_position = local_resolve_tube_position(checkpoints, trial_meta);
angle_deg = local_resolve_numeric_meta(trial_meta, checkpoints, 'angle_deg');
repeat_n = local_resolve_numeric_meta(trial_meta, checkpoints, 'repeat');
trial_id = local_resolve_trial_id(trial_meta, data_path);

% Ensure checkpoint volume is set for error scoring
checkpoints.volume_ml = volume_ml;

extracted = wulpus_extract_checkpoints(tracks, checkpoints);
err_tbl = wulpus_checkpoint_errors(extracted, checkpoints, params);

n = height(err_tbl);
meta_tbl = table( ...
    repmat(string(trial_id), n, 1), ...
    repmat(string(data_path), n, 1), ...
    repmat(string(resolved_method), n, 1), ...
    repmat(volume_ml, n, 1), ...
    repmat(string(tube_position), n, 1), ...
    repmat(angle_deg, n, 1), ...
    repmat(repeat_n, n, 1), ...
    'VariableNames', { ...
        'trial_id', 'data_path', 'track_method', 'volume_ml', ...
        'tube_position', 'angle_deg', 'repeat'});
err_tbl = [meta_tbl, err_tbl];

meta = struct();
meta.trial_id = trial_id;
meta.data_path = data_path;
meta.track_method = resolved_method;
meta.volume_ml = volume_ml;
meta.tube_position = tube_position;
meta.angle_deg = angle_deg;
meta.repeat = repeat_n;
meta.start_frame = checkpoints.start_frame;
meta.mid_frame = checkpoints.mid_frame;
meta.end_frame = checkpoints.end_frame;
meta.gates_path = gate_paths.gates;
meta.tracks_path = gate_paths.tracks;
meta.checkpoints_path = cp_path;
end


function method = local_resolve_track_method(requested, gates, gates_path)
if ~isempty(requested)
    method = lower(char(string(requested)));
    return;
end
if isstruct(gates) && isfield(gates, 'track_method') && ~isempty(gates.track_method)
    method = lower(char(string(gates.track_method)));
    return;
end
gl = lower(gates_path);
if contains(gl, '.xcorr.gates.json')
    method = 'xcorr';
elseif contains(gl, '.peak.gates.json')
    method = 'peak';
else
    method = 'peak';
end
end


function volume_ml = local_resolve_volume(checkpoints, trial_meta)
volume_ml = NaN;
if isfield(checkpoints, 'volume_ml') && ~isempty(checkpoints.volume_ml)
    volume_ml = double(checkpoints.volume_ml);
end
if (~isfinite(volume_ml) || isempty(volume_ml)) && isfield(trial_meta, 'volume_ml') ...
        && ~isempty(trial_meta.volume_ml)
    volume_ml = double(trial_meta.volume_ml);
end
if ~isfinite(volume_ml)
    error('wulpus_score_trial:missingVolume', ...
        'volume_ml missing from checkpoints and trial_meta');
end
if volume_ml < 0
    error('wulpus_score_trial:badVolume', 'volume_ml must be >= 0');
end
end


function tube_position = local_resolve_tube_position(checkpoints, trial_meta)
% Prefer checkpoint sidecar (set in offline viewer), then trial_meta override.
tube_position = '';
if isfield(checkpoints, 'tube_position') && ~isempty(checkpoints.tube_position)
    tube_position = strtrim(char(string(checkpoints.tube_position)));
end
if isempty(tube_position) && isfield(trial_meta, 'tube_position') ...
        && ~isempty(trial_meta.tube_position)
    tube_position = strtrim(char(string(trial_meta.tube_position)));
end
if strcmpi(tube_position, 'null') || strcmpi(tube_position, 'none')
    tube_position = '';
end
allowed = {'center', 'end_A', 'end_B', ''};
if ~ismember(tube_position, allowed)
    warning('wulpus_score_trial:badTubePosition', ...
        'Unrecognized tube_position ''%s''; expected center/end_A/end_B.', ...
        tube_position);
end
end


function value = local_resolve_string_meta(trial_meta, field_name, default_value)
value = default_value;
if isfield(trial_meta, field_name) && ~isempty(trial_meta.(field_name))
    value = strtrim(char(string(trial_meta.(field_name))));
end
end


function value = local_resolve_numeric_meta(trial_meta, checkpoints, field_name)
value = NaN;
if isfield(trial_meta, field_name) && ~isempty(trial_meta.(field_name))
    value = double(trial_meta.(field_name));
    return;
end
if isfield(checkpoints, field_name) && ~isempty(checkpoints.(field_name))
    value = double(checkpoints.(field_name));
end
end


function trial_id = local_resolve_trial_id(trial_meta, data_path)
if isfield(trial_meta, 'trial_id') && ~isempty(trial_meta.trial_id)
    trial_id = char(string(trial_meta.trial_id));
    return;
end
[~, name, ~] = fileparts(data_path);
if isempty(name)
    trial_id = 'trial';
else
    trial_id = name;
end
end
