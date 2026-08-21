function [trials, skipped] = wulpus_discover_trials(data_root)
%WULPUS_DISCOVER_TRIALS Find gated+checkpointed trials under a data root.
%
%   trials = wulpus_discover_trials(data_root)
%   [trials, skipped] = wulpus_discover_trials(data_root)
%
%   Scans for *.checkpoints.json (data_root itself and one level of
%   subfolders). A trial is complete when sibling gate+track sidecars exist.
%
%   trials table columns match the batch manifest shape:
%     trial_id, data_path, track_method, volume_ml, tube_position, angle_deg, repeat
%
%   Metadata (volume, tube_position, angle, repeat) is read from checkpoints.
%   track_method is '' (auto) unless only one method pair is present.

if nargin < 1 || isempty(data_root)
    error('wulpus_discover_trials:missingRoot', 'data_root is required');
end
if ~isfolder(data_root)
    error('wulpus_discover_trials:badRoot', 'Not a folder: %s', data_root);
end

cp_files = local_find_checkpoint_files(data_root);
skipped = strings(0, 1);

trial_id = strings(0, 1);
data_path = strings(0, 1);
track_method = strings(0, 1);
volume_ml = zeros(0, 1);
tube_position = strings(0, 1);
angle_deg = zeros(0, 1);
repeat = zeros(0, 1);

for i = 1:numel(cp_files)
    cp_path = cp_files{i};
    [folder, name, ~] = fileparts(cp_path);
    % name ends with .checkpoints
    if endsWith(lower(name), '.checkpoints')
        stem_name = name(1:end - numel('.checkpoints'));
    else
        stem_name = name;
    end
    stem = fullfile(folder, stem_name);

    [ok, method, reason] = local_has_gate_track_pair(stem);
    if ~ok
        skipped(end+1) = string(sprintf('%s | %s', cp_path, reason)); %#ok<AGROW>
        continue;
    end

    try
        cps = jsondecode(fileread(cp_path));
    catch ME
        skipped(end+1) = string(sprintf('%s | bad JSON: %s', cp_path, ME.message)); %#ok<AGROW>
        continue;
    end

    zip_path = [stem '.zip'];
    if isfile(zip_path)
        dpath = zip_path;
    else
        dpath = folder;
    end

    [~, folder_name] = fileparts(folder);
    if ~isempty(folder_name) && ~strcmpi(folder, data_root)
        tid = folder_name;
    else
        tid = stem_name;
    end

    vol = local_opt_num(cps, 'volume_ml');
    ang = local_opt_num(cps, 'angle_deg');
    rep = local_opt_num(cps, 'repeat');
    pos = local_opt_str(cps, 'tube_position');

    trial_id(end+1, 1) = string(tid); %#ok<AGROW>
    data_path(end+1, 1) = string(dpath); %#ok<AGROW>
    track_method(end+1, 1) = string(method); %#ok<AGROW>
    volume_ml(end+1, 1) = vol; %#ok<AGROW>
    tube_position(end+1, 1) = string(pos); %#ok<AGROW>
    angle_deg(end+1, 1) = ang; %#ok<AGROW>
    repeat(end+1, 1) = rep; %#ok<AGROW>
end

trials = table(trial_id, data_path, track_method, volume_ml, tube_position, ...
    angle_deg, repeat);
end


function files = local_find_checkpoint_files(data_root)
files = {};
hits = dir(fullfile(data_root, '*.checkpoints.json'));
for i = 1:numel(hits)
    files{end+1} = fullfile(data_root, hits(i).name); %#ok<AGROW>
end
subs = dir(data_root);
for i = 1:numel(subs)
    if ~subs(i).isdir || startsWith(subs(i).name, '.')
        continue;
    end
    if strcmp(subs(i).name, '.') || strcmp(subs(i).name, '..')
        continue;
    end
    sub = fullfile(data_root, subs(i).name);
    hits = dir(fullfile(sub, '*.checkpoints.json'));
    for j = 1:numel(hits)
        files{end+1} = fullfile(sub, hits(j).name); %#ok<AGROW>
    end
end
files = unique(files, 'stable');
end


function [ok, method, reason] = local_has_gate_track_pair(stem)
peak_g = [stem '.peak.gates.json'];
peak_t = [stem '.peak.tracks.parquet'];
xc_g = [stem '.xcorr.gates.json'];
xc_t = [stem '.xcorr.tracks.parquet'];
legacy_g = [stem '.gates.json'];
legacy_t = [stem '.tracks.parquet'];

has_peak = isfile(peak_g) && isfile(peak_t);
has_xc = isfile(xc_g) && isfile(xc_t);
has_legacy = isfile(legacy_g) && isfile(legacy_t);

if has_peak && has_xc
    ok = true;
    method = 'peak';  % default when both present; override via optional CSV
    reason = '';
    return;
end
if has_peak
    ok = true; method = 'peak'; reason = ''; return;
end
if has_xc
    ok = true; method = 'xcorr'; reason = ''; return;
end
if has_legacy
    ok = true; method = ''; reason = ''; return;
end
ok = false;
method = '';
reason = 'missing gate/track sidecar pair';
end


function v = local_opt_num(s, name)
v = NaN;
if ~isstruct(s) || ~isfield(s, name) || isempty(s.(name))
    return;
end
try
    v = double(s.(name));
catch
    v = NaN;
end
end


function v = local_opt_str(s, name)
v = '';
if ~isstruct(s) || ~isfield(s, name) || isempty(s.(name))
    return;
end
v = strtrim(char(string(s.(name))));
if strcmpi(v, 'null') || strcmpi(v, 'none')
    v = '';
end
end
