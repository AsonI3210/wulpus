function [gates, tracks, paths] = wulpus_load_gates(data_path, track_method)
%WULPUS_LOAD_GATES Load offline-viewer gate / track sidecars for a trial.
%
%   [gates, tracks, paths] = wulpus_load_gates(data_path)
%   [gates, tracks, paths] = wulpus_load_gates(data_path, track_method)
%
%   Accepts:
%     - path to a measurement .zip (sidecars are siblings)
%     - path to an unzipped trial folder containing those sidecars
%     - path to a .gates.json / .*.gates.json or .tracks.parquet file
%
%   track_method (optional): 'peak' or 'xcorr'. Required when both method-tagged
%   sidecar pairs exist. Legacy untagged stem.gates.json / stem.tracks.parquet
%   are still supported.
%
%   Tagged filenames:
%     stem.peak.gates.json  / stem.peak.tracks.parquet
%     stem.xcorr.gates.json / stem.xcorr.tracks.parquet

if nargin < 1 || isempty(data_path)
    error('wulpus_load_gates:missingPath', 'data_path is required');
end
if nargin < 2
    track_method = '';
end
if ~isempty(track_method)
    track_method = lower(char(string(track_method)));
    if ~ismember(track_method, {'peak', 'xcorr'})
        error('wulpus_load_gates:badMethod', ...
            'track_method must be ''peak'' or ''xcorr'', got: %s', track_method);
    end
end

[gates_path, tracks_path] = local_resolve_sidecar_paths(data_path, track_method);

if ~isfile(gates_path)
    error('wulpus_load_gates:missingGates', 'Gate JSON not found: %s', gates_path);
end
if ~isfile(tracks_path)
    error('wulpus_load_gates:missingTracks', 'Tracks parquet not found: %s', tracks_path);
end

gates = jsondecode(fileread(gates_path));
tracks = parquetread(tracks_path);

paths = struct();
paths.gates = gates_path;
paths.tracks = tracks_path;
end


function [gates_path, tracks_path] = local_resolve_sidecar_paths(data_path, track_method)
if isfolder(data_path)
    stems = local_candidate_stems_in_folder(data_path);
    if isempty(stems)
        error('wulpus_load_gates:noGatesInFolder', ...
            'No gate sidecars in folder: %s', data_path);
    end
    if numel(stems) > 1 && isempty(track_method)
        error('wulpus_load_gates:ambiguousGates', ...
            'Multiple recording stems with gates in %s; pass a .zip path.', data_path);
    end
    [gates_path, tracks_path] = local_pick_for_stem(stems{1}, track_method);
    return;
end

if ~isfile(data_path)
    error('wulpus_load_gates:invalidPath', 'Not a file or folder: %s', data_path);
end

[folder, name, ext] = fileparts(data_path);
ext_l = lower(ext);
full_l = lower([name ext]);

if strcmp(ext_l, '.zip')
    [gates_path, tracks_path] = local_pick_for_stem(fullfile(folder, name), track_method);
    return;
end

if endsWith(full_l, '.gates.json')
    gates_path = data_path;
    tracks_path = local_tracks_sibling(gates_path);
    return;
end

if endsWith(full_l, '.tracks.parquet')
    tracks_path = data_path;
    gates_path = local_gates_sibling(tracks_path);
    return;
end

if strcmp(ext_l, '.parquet') && strcmpi(name, 'data')
    stems = local_candidate_stems_in_folder(folder);
    if numel(stems) ~= 1
        error('wulpus_load_gates:needSidecar', ...
            'Expected one recording stem with gates beside data.parquet in %s', folder);
    end
    [gates_path, tracks_path] = local_pick_for_stem(stems{1}, track_method);
    return;
end

error('wulpus_load_gates:unsupportedPath', ...
    ['Unsupported path. Pass a .zip, trial folder, .gates.json, or .tracks.parquet.\n', ...
     'Got: %s'], data_path);
end


function [gates_path, tracks_path] = local_pick_for_stem(stem, track_method)
peak_g = [stem '.peak.gates.json'];
peak_t = [stem '.peak.tracks.parquet'];
xc_g = [stem '.xcorr.gates.json'];
xc_t = [stem '.xcorr.tracks.parquet'];
legacy_g = [stem '.gates.json'];
legacy_t = [stem '.tracks.parquet'];

has_peak = isfile(peak_g) && isfile(peak_t);
has_xc = isfile(xc_g) && isfile(xc_t);
has_legacy = isfile(legacy_g) && isfile(legacy_t);

if ~isempty(track_method)
    if strcmp(track_method, 'peak')
        if has_peak
            gates_path = peak_g; tracks_path = peak_t; return;
        end
        if has_legacy
            gates_path = legacy_g; tracks_path = legacy_t; return;
        end
    else
        if has_xc
            gates_path = xc_g; tracks_path = xc_t; return;
        end
        if has_legacy
            % legacy may have been saved as xcorr before tagging existed
            gates_path = legacy_g; tracks_path = legacy_t; return;
        end
    end
    error('wulpus_load_gates:methodMissing', ...
        'No sidecars for method ''%s'' near stem: %s', track_method, stem);
end

if has_peak && has_xc
    error('wulpus_load_gates:ambiguousGates', ...
        ['Both peak and xcorr sidecars exist for %s.\n', ...
         'Pass track_method ''peak'' or ''xcorr''.'], stem);
end
if has_peak
    gates_path = peak_g; tracks_path = peak_t; return;
end
if has_xc
    gates_path = xc_g; tracks_path = xc_t; return;
end
if has_legacy
    gates_path = legacy_g; tracks_path = legacy_t; return;
end
error('wulpus_load_gates:missingGates', 'No gate/track sidecars found for stem: %s', stem);
end


function stems = local_candidate_stems_in_folder(folder)
hits = dir(fullfile(folder, '*.gates.json'));
stems = {};
for i = 1:numel(hits)
    n = hits(i).name;
    nl = lower(n);
    if endsWith(nl, '.peak.gates.json')
        stem_name = n(1:end-numel('.peak.gates.json'));
    elseif endsWith(nl, '.xcorr.gates.json')
        stem_name = n(1:end-numel('.xcorr.gates.json'));
    elseif endsWith(nl, '.gates.json')
        stem_name = n(1:end-numel('.gates.json'));
    else
        continue;
    end
    stems{end+1} = fullfile(folder, stem_name); %#ok<AGROW>
end
stems = unique(stems, 'stable');
end


function tracks_path = local_tracks_sibling(gates_path)
% foo.peak.gates.json -> foo.peak.tracks.parquet
% foo.gates.json -> foo.tracks.parquet
[folder, name, ~] = fileparts(gates_path); % name = foo.peak.gates or foo.gates
if endsWith(lower(name), '.gates')
    stem = name(1:end-6);
else
    stem = name;
end
tracks_path = fullfile(folder, [stem '.tracks.parquet']);
end


function gates_path = local_gates_sibling(tracks_path)
[folder, name, ~] = fileparts(tracks_path);
if endsWith(lower(name), '.tracks')
    stem = name(1:end-7);
else
    stem = name;
end
gates_path = fullfile(folder, [stem '.gates.json']);
end
