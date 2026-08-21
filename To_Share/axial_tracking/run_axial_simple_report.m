%% Build copy-ready report figures from out_simple/*/ CSVs.
% Combined plots go to out_simple/figures/
% Per-trial copies go to each trial's figures/ folder.

this_dir = fileparts(mfilename('fullpath'));
if isempty(this_dir)
    this_dir = pwd;
end
addpath(fullfile(this_dir, 'axial_simple'));
axsimple_setup();

fig_paths = axsimple_plot_report_all();
fprintf('Report figures:\n');
for i = 1:numel(fig_paths)
    fprintf('  %s\n', fig_paths(i));
end
axsimple_open(fig_paths(1));
if numel(fig_paths) >= 2
    axsimple_open(fig_paths(2));
end
