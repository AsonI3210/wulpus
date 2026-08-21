function manifest = wulpus_filter_trials(manifest, trial_select)
%WULPUS_FILTER_TRIALS Keep discovered/manifest rows matching trial_select.
%
%   manifest = wulpus_filter_trials(manifest, trial_select)
%
%   trial_select:
%     '' or {}     -> return manifest unchanged
%     'FolderName' -> keep rows whose trial_id equals FolderName
%                     (case-insensitive) or whose data_path contains
%                     that folder name as a path segment
%     cellstr      -> union of matches for each name
%
%   Errors if nothing matches, listing available trial_id values.

if nargin < 1 || ~istable(manifest)
    error('wulpus_filter_trials:badManifest', 'manifest must be a table');
end
if nargin < 2 || isempty(trial_select)
    return;
end

names = local_normalize_names(trial_select);
if isempty(names)
    return;
end

if ~ismember('trial_id', manifest.Properties.VariableNames)
    error('wulpus_filter_trials:missingId', 'manifest missing trial_id');
end
if ~ismember('data_path', manifest.Properties.VariableNames)
    error('wulpus_filter_trials:missingPath', 'manifest missing data_path');
end

keep = false(height(manifest), 1);
for i = 1:height(manifest)
    tid = local_slug(manifest.trial_id(i));
    dpath = local_slug(manifest.data_path(i));
    dpath = strrep(dpath, '\', '/');
    for n = 1:numel(names)
        key = local_slug(names{n});
        if strcmp(tid, key)
            keep(i) = true;
            break;
        end
        % Path segment match: .../key or .../key/... or .../key.zip stem folder
        if contains(dpath, ['/' key '/']) || endsWith(dpath, ['/' key]) ...
                || contains(dpath, ['/' key '.'])
            keep(i) = true;
            break;
        end
        % Bare relative path equality
        if strcmp(dpath, key)
            keep(i) = true;
            break;
        end
    end
end

filtered = manifest(keep, :);
if height(filtered) == 0
    available = unique(string(manifest.trial_id), 'stable');
    error('wulpus_filter_trials:noMatch', ...
        ['No trials matched trial_select=%s\n', ...
         'Available trial_id values:\n  %s'], ...
        strjoin(names, ', '), strjoin(cellstr(available), '\n  '));
end
manifest = filtered;
end


function names = local_normalize_names(trial_select)
if isstring(trial_select) || ischar(trial_select)
    trial_select = cellstr(string(trial_select));
end
if ~iscell(trial_select)
    error('wulpus_filter_trials:badSelect', ...
        'trial_select must be char/string/cellstr');
end
names = {};
for i = 1:numel(trial_select)
    s = strtrim(char(string(trial_select{i})));
    if isempty(s)
        continue;
    end
    % Strip trailing separators
    while ~isempty(s) && (s(end) == '/' || s(end) == '\')
        s = s(1:end-1);
    end
    % If a path was passed, use the last folder name
    [~, leaf, ext] = fileparts(s);
    if ~isempty(ext) && ~strcmpi(ext, '.zip')
        leaf = [leaf ext]; %#ok<AGROW>
    elseif strcmpi(ext, '.zip')
        % keep leaf as stem without .zip (fileparts already strips ext)
    end
    if isempty(leaf)
        leaf = s;
    end
    names{end+1} = local_slug(leaf); %#ok<AGROW>
end
names = unique(names, 'stable');
end


function s = local_slug(v)
% Lowercase; treat '_' and '-' as the same so Aug14_TinyWire matches Aug14-TinyWire.
s = lower(strtrim(char(string(v))));
s = strrep(s, '_', '-');
end
