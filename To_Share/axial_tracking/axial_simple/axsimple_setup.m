function paths = axsimple_setup()
%AXSIMPLE_SETUP Put this package + shared loaders on the MATLAB path.

paths = axsimple_paths();
addpath(paths.pkg_dir);
if isfolder(paths.playback_dir)
    addpath(paths.playback_dir);
end
if isfolder(paths.axial_tracking_dir)
    addpath(paths.axial_tracking_dir);
end
end
