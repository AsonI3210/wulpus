function paths = wulpus_manual_paths(trial_folder_names, data_dir)
%WULPUS_MANUAL_PATHS Directories for manual_bmode package and trial data.
%
%   paths = wulpus_manual_paths()
%   paths = wulpus_manual_paths(trial_folder_names)
%   paths = wulpus_manual_paths(trial_folder_names, data_dir)
%
%   pkg_dir      - this folder (manual_bmode/)
%   data_dir     - parent matlab_bmode/ (or data_dir override when provided)
%   trial_dirs   - cell of full paths, one per folder name
%   trial1_dir   - trial_dirs{1} when present (legacy alias)
%   trial2_dir   - trial_dirs{2} when present (legacy alias)

if nargin < 1
    trial_folder_names = {'Trial1', 'Trial2'};
end

paths = struct();
paths.pkg_dir = fileparts(mfilename('fullpath'));
if nargin >= 2 && ~isempty(data_dir)
    paths.data_dir = data_dir;
else
    paths.data_dir = fileparts(paths.pkg_dir);
end
paths.trial_dirs = cellfun(@(name) fullfile(paths.data_dir, name), ...
    trial_folder_names, 'UniformOutput', false);

if numel(paths.trial_dirs) >= 1
    paths.trial1_dir = paths.trial_dirs{1};
end
if numel(paths.trial_dirs) >= 2
    paths.trial2_dir = paths.trial_dirs{2};
end
end
