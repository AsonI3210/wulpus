function paths = axsimple_paths()
%AXSIMPLE_PATHS Directories for the parallel axial-simple track.

paths = struct();
paths.pkg_dir = fileparts(mfilename('fullpath'));
paths.matlab_bmode = fileparts(paths.pkg_dir);
paths.playback_dir = fullfile(paths.matlab_bmode, 'playback');
paths.axial_tracking_dir = fullfile(paths.matlab_bmode, 'axial_tracking');
paths.data_dir = fullfile(paths.matlab_bmode, 'data');
paths.out_root = fullfile(paths.matlab_bmode, 'out_simple');
end
