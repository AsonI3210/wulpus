function [checkpoints, path] = wulpus_load_checkpoints(data_path)
%WULPUS_LOAD_CHECKPOINTS Load trial start/mid/end frame sidecar JSON.
%
%   [checkpoints, path] = wulpus_load_checkpoints(data_path)
%
%   Accepts:
%     - path to a measurement .zip (sidecar is a sibling)
%     - path to an unzipped trial folder containing the sidecar
%     - path to a .checkpoints.json file
%
%   Required fields: start_frame, mid_frame, end_frame

if nargin < 1 || isempty(data_path)
    error('wulpus_load_checkpoints:missingPath', 'data_path is required');
end

path = local_resolve_checkpoint_path(data_path);
if ~isfile(path)
    error('wulpus_load_checkpoints:missingFile', 'Checkpoint JSON not found: %s', path);
end

checkpoints = jsondecode(fileread(path));
local_require_field(checkpoints, 'start_frame');
local_require_field(checkpoints, 'mid_frame');
local_require_field(checkpoints, 'end_frame');

checkpoints.start_frame = double(checkpoints.start_frame);
checkpoints.mid_frame = double(checkpoints.mid_frame);
checkpoints.end_frame = double(checkpoints.end_frame);

if any([checkpoints.start_frame, checkpoints.mid_frame, checkpoints.end_frame] < 0)
    error('wulpus_load_checkpoints:badFrames', 'Checkpoint frames must be >= 0');
end
end


function path = local_resolve_checkpoint_path(data_path)
if isfolder(data_path)
    hits = dir(fullfile(data_path, '*.checkpoints.json'));
    if isempty(hits)
        error('wulpus_load_checkpoints:noneInFolder', ...
            'No *.checkpoints.json in folder: %s', data_path);
    end
    if numel(hits) > 1
        error('wulpus_load_checkpoints:ambiguous', ...
            'Multiple checkpoint files in %s; pass a .zip or .checkpoints.json path.', ...
            data_path);
    end
    path = fullfile(data_path, hits(1).name);
    return;
end

if ~isfile(data_path)
    error('wulpus_load_checkpoints:invalidPath', 'Not a file or folder: %s', data_path);
end

[folder, name, ext] = fileparts(data_path);
full_l = lower([name ext]);

if strcmpi(ext, '.zip')
    path = fullfile(folder, [name '.checkpoints.json']);
    return;
end

if endsWith(full_l, '.checkpoints.json')
    path = data_path;
    return;
end

% Sibling of a gates/tracks sidecar: strip known compound suffixes
stem_name = name;
nl = lower(name);
suffixes = { ...
    '.peak.gates', '.xcorr.gates', '.gates', ...
    '.peak.tracks', '.xcorr.tracks', '.tracks'};
for i = 1:numel(suffixes)
    s = suffixes{i};
    if endsWith(nl, s)
        stem_name = name(1:end - numel(s));
        break;
    end
end
path = fullfile(folder, [stem_name '.checkpoints.json']);
end


function local_require_field(s, field_name)
if ~isstruct(s) || ~isfield(s, field_name) || isempty(s.(field_name))
    error('wulpus_load_checkpoints:missingField', ...
        'Checkpoint JSON missing required field: %s', field_name);
end
end
