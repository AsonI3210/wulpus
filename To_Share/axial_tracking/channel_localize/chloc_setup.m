function paths = chloc_setup()
%CHLOC_SETUP Put this package + shared loaders on the MATLAB path.

paths = chloc_paths();
addpath(paths.pkg_dir);
if isfolder(paths.playback_dir)
    addpath(paths.playback_dir);
end
if isfolder(paths.axial_tracking_dir)
    addpath(paths.axial_tracking_dir);
end
if isfolder(paths.axial_simple_dir)
    addpath(paths.axial_simple_dir);
end
end
