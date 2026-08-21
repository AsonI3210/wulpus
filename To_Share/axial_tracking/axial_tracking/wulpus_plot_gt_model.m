function out_path = wulpus_plot_gt_model(params, fig_dir)
%WULPUS_PLOT_GT_MODEL Methods figure for physical tube GT model.
%
%   out_path = wulpus_plot_gt_model()
%   out_path = wulpus_plot_gt_model(params, fig_dir)

if nargin < 1 || isempty(params)
    params = wulpus_tube_gt_params();
end
if nargin < 2 || isempty(fig_dir)
    error('wulpus_plot_gt_model:missingFigDir', 'fig_dir is required');
end
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

V = linspace(0, 15, 151);
gt = wulpus_tube_gt_model(V, params);
dID = gt.id_mm - gt.id_mm(1);
dOD = gt.od_mm - gt.od_mm(1);
dTh = gt.thickness_mm - gt.thickness_mm(1);

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 900 500]);
tl = tiledlayout(fig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');

ax1 = nexttile(tl);
plot(ax1, V, gt.id_mm, 'LineWidth', 1.5); hold(ax1, 'on');
plot(ax1, V, gt.od_mm, 'LineWidth', 1.5);
plot(ax1, V, gt.thickness_mm, 'LineWidth', 1.5);
hold(ax1, 'off');
xlabel(ax1, 'V_{inj} [mL]');
ylabel(ax1, 'Size [mm]');
legend(ax1, {'ID', 'OD', 'Thickness'}, 'Location', 'best');
title(ax1, sprintf('GT absolute (l=%.2f m, ID_0=%.1f, OD_0=%.1f)', ...
    params.l_m, 2*params.r1_m*1e3, 2*params.R1_m*1e3));
grid(ax1, 'on');

ax2 = nexttile(tl);
plot(ax2, V, dID, 'LineWidth', 1.5); hold(ax2, 'on');
plot(ax2, V, dOD, 'LineWidth', 1.5);
plot(ax2, V, dTh, 'LineWidth', 1.5);
hold(ax2, 'off');
xlabel(ax2, 'V_{inj} [mL]');
ylabel(ax2, '\Delta from V=0 [mm]');
legend(ax2, {'\Delta ID', '\Delta OD', '\Delta Thickness'}, 'Location', 'best');
title(ax2, 'GT expansion');
grid(ax2, 'on');

out_path = fullfile(fig_dir, 'gt_model_curves.png');
local_save_fig(fig, out_path);
drawnow;
out_path = string(out_path);
end


function local_save_fig(fig, out_path)
try
    exportgraphics(fig, out_path, 'Resolution', 150);
catch
    try
        print(fig, out_path, '-dpng', '-r150');
    catch
        saveas(fig, out_path);
    end
end
figure(fig);
end
