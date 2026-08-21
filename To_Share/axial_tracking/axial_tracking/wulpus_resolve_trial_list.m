function [manifest, trial_select, used_csv] = wulpus_resolve_trial_list( ...
    data_root, trial_select, manifest_path, out_dir)
%WULPUS_RESOLVE_TRIAL_LIST Discover or read CSV, then apply trial_select.
%
%   [manifest, trial_select, used_csv] = wulpus_resolve_trial_list( ...
%       data_root, trial_select, manifest_path, out_dir)
%
%   Footgun: if manifest_path is a bare folder name under data_root (not a
%   CSV), treat it as trial_select and discover instead.

if nargin < 4
    out_dir = '';
end
if nargin < 3
    manifest_path = '';
end
if nargin < 2
    trial_select = '';
end

used_csv = false;
manifest_path = local_str(manifest_path);
trial_select = local_str_or_cell(trial_select);

% --- Footgun: folder name stuffed into manifest_path ---
if ~isempty(manifest_path) && ~local_is_csv_manifest(manifest_path, data_root)
    candidate = fullfile(data_root, manifest_path);
    if isfolder(candidate) || isfolder(manifest_path)
        fprintf(['Note: manifest_path=''%s'' looks like a trial folder, ', ...
            'not a CSV. Using trial_select instead.\n'], manifest_path);
        if isempty(trial_select)
            trial_select = manifest_path;
        end
        manifest_path = '';
    end
end

if ~isempty(manifest_path) && local_is_csv_manifest(manifest_path, data_root)
    csv_path = manifest_path;
    if ~isfile(csv_path)
        alt = fullfile(data_root, manifest_path);
        if isfile(alt)
            csv_path = alt;
        end
    end
    fprintf('Using manifest CSV: %s\n', csv_path);
    [parent, leaf] = fileparts(data_root);
    if strcmpi(leaf, 'data')
        base = parent;
    else
        base = data_root;
    end
    manifest = wulpus_read_trial_manifest(csv_path, base);
    used_csv = true;
else
    fprintf('Discovering trials under: %s\n', data_root);
    [manifest, skipped] = wulpus_discover_trials(data_root);
    if ~isempty(skipped) && ~isempty(out_dir)
        skip_path = fullfile(out_dir, 'discover_skipped.txt');
        fid = fopen(skip_path, 'w');
        if fid >= 0
            fprintf(fid, '%s\n', skipped);
            fclose(fid);
        end
        fprintf('  skipped %d incomplete package(s) -> %s\n', ...
            numel(skipped), skip_path);
    elseif ~isempty(skipped)
        fprintf('  skipped %d incomplete package(s)\n', numel(skipped));
    end
    fprintf('  found %d complete trial(s)\n', height(manifest));
end

if ~isempty(trial_select)
    fprintf('Filtering to trial_select=%s\n', local_select_label(trial_select));
    manifest = wulpus_filter_trials(manifest, trial_select);
    fprintf('  kept %d trial(s)\n', height(manifest));
end
end


function tf = local_is_csv_manifest(manifest_path, data_root)
p = char(string(manifest_path));
pl = lower(p);
if endsWith(pl, '.csv')
    tf = true;
    return;
end
if isfile(p)
    tf = endsWith(lower(p), '.csv');
    return;
end
alt = fullfile(data_root, p);
if isfile(alt)
    tf = endsWith(lower(alt), '.csv');
    return;
end
tf = false;
end


function s = local_str(v)
if isempty(v)
    s = '';
else
    s = char(string(v));
    s = strtrim(s);
end
end


function v = local_str_or_cell(v)
if isempty(v)
    v = '';
    return;
end
if iscell(v) || isstring(v)
    return;
end
v = char(string(v));
end


function label = local_select_label(trial_select)
if iscell(trial_select)
    label = strjoin(trial_select, ', ');
elseif isstring(trial_select)
    label = strjoin(cellstr(trial_select), ', ');
else
    label = char(string(trial_select));
end
end
