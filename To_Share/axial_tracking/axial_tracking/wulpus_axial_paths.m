function paths = wulpus_axial_paths(data_dir)
%WULPUS_AXIAL_PATHS Directories for the axial-tracking package.
%
%   paths = wulpus_axial_paths()
%   paths = wulpus_axial_paths(data_dir)
%
%   pkg_dir  - this folder (axial_tracking/)
%   data_dir - parent matlab_bmode/ (or override)
%   playback_dir - sibling playback/ package

paths = struct();
paths.pkg_dir = fileparts(mfilename('fullpath'));
if nargin >= 1 && ~isempty(data_dir)
    paths.data_dir = data_dir;
else
    paths.data_dir = fileparts(paths.pkg_dir);
end
paths.playback_dir = fullfile(paths.data_dir, 'playback');
paths.axial_simple_dir = fullfile(paths.data_dir, 'axial_simple');
end
