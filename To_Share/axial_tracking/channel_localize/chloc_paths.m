function paths = chloc_paths()
%CHLOC_PATHS Directories for the channel-position localization package.

paths = struct();
paths.pkg_dir = fileparts(mfilename('fullpath'));
paths.matlab_bmode = fileparts(paths.pkg_dir);
paths.playback_dir = fullfile(paths.matlab_bmode, 'playback');
paths.axial_tracking_dir = fullfile(paths.matlab_bmode, 'axial_tracking');
paths.axial_simple_dir = fullfile(paths.matlab_bmode, 'axial_simple');
paths.data_dir = fullfile(paths.matlab_bmode, 'data');
paths.out_root = fullfile(paths.matlab_bmode, 'out_localize');
end
