function manifest = wulpus_read_trial_manifest(manifest_path, base_dir)
%WULPUS_READ_TRIAL_MANIFEST Read Phase C trial list CSV and resolve paths.
%
%   manifest = wulpus_read_trial_manifest(manifest_path)
%   manifest = wulpus_read_trial_manifest(manifest_path, base_dir)
%
%   Required columns: trial_id, data_path
%   Optional: track_method, volume_ml, tube_position, angle_deg, repeat
%
%   Relative data_path values are resolved against base_dir (default:
%   matlab_bmode/ parent of axial_tracking/).

if nargin < 1 || isempty(manifest_path)
    error('wulpus_read_trial_manifest:missingPath', 'manifest_path is required');
end
if ~isfile(manifest_path)
    error('wulpus_read_trial_manifest:missingFile', 'Manifest not found: %s', manifest_path);
end
if nargin < 2 || isempty(base_dir)
    paths = wulpus_axial_paths();
    base_dir = paths.data_dir;
end

manifest = readtable(manifest_path, 'TextType', 'string');
required = {'trial_id', 'data_path'};
for i = 1:numel(required)
    if ~ismember(required{i}, manifest.Properties.VariableNames)
        error('wulpus_read_trial_manifest:missingColumn', ...
            'Manifest missing required column: %s', required{i});
    end
end

optional = {'track_method', 'volume_ml', 'tube_position', 'angle_deg', 'repeat'};
for i = 1:numel(optional)
    name = optional{i};
    if ~ismember(name, manifest.Properties.VariableNames)
        if ismember(name, {'volume_ml', 'angle_deg', 'repeat'})
            manifest.(name) = nan(height(manifest), 1);
        else
            manifest.(name) = strings(height(manifest), 1);
        end
    end
end

% Normalize string columns / blanks
for i = 1:height(manifest)
    manifest.trial_id(i) = string(strtrim(char(manifest.trial_id(i))));
    manifest.data_path(i) = string(strtrim(char(manifest.data_path(i))));
    manifest.track_method(i) = local_blank_to_empty(manifest.track_method(i));
    manifest.tube_position(i) = local_blank_to_empty(manifest.tube_position(i));
end

% Resolve relative paths
for i = 1:height(manifest)
    p = char(manifest.data_path(i));
    if isempty(p)
        error('wulpus_read_trial_manifest:emptyPath', ...
            'Row %d has empty data_path', i);
    end
    if ~isfile(p) && ~isfolder(p)
        candidate = fullfile(base_dir, p);
        if isfile(candidate) || isfolder(candidate)
            manifest.data_path(i) = string(candidate);
        end
    end
end
end


function s = local_blank_to_empty(value)
if ismissing(value)
    s = "";
    return;
end
s = string(strtrim(char(string(value))));
if s == "<missing>" || s == "NaN"
    s = "";
end
end
