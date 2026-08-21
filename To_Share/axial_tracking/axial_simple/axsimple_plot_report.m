function fig_paths = axsimple_plot_report(err_tbl, avg_tbl, fig_dir, trial_label)
%AXSIMPLE_PLOT_REPORT Copy-ready per-channel accuracy + average vs best single.
%
%   fig_paths = axsimple_plot_report(err_tbl, avg_tbl, fig_dir)
%   fig_paths = axsimple_plot_report(err_tbl, avg_tbl, fig_dir, trial_label)

if nargin < 3 || isempty(fig_dir)
    error('axsimple_plot_report:missingFigDir', 'fig_dir is required');
end
if nargin < 4 || isempty(trial_label)
    trial_label = '';
end
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

fig_paths = strings(0, 1);
p = local_channel_errors(err_tbl, trial_label, ...
    fullfile(fig_dir, 'report_channel_errors.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end
p = local_avg_vs_best(avg_tbl, trial_label, ...
    fullfile(fig_dir, 'report_avg_vs_best.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end
end


function out_path = local_channel_errors(err_tbl, trial_label, out_path)
ok = local_scored(err_tbl) & isfinite(err_tbl.delta_err);
if ~any(ok)
    out_path = "";
    return;
end
tx = double(err_tbl.tx_rx_id);
err = err_tbl.delta_err;
err(~ok) = NaN;

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [80 80 780 440]);
ax = axes(fig);
bar(ax, tx, err, 0.7, 'FaceColor', [0.30 0.47 0.66], 'EdgeColor', 'none');
hold(ax, 'on');
yline(ax, 0, 'k-', 'LineWidth', 1.0);
hold(ax, 'off');
xlabel(ax, 'Receive channel (tx\_rx\_id)');
ylabel(ax, 'Mid \Delta OD error (mm)');
ttl = 'Per-channel mid \Delta OD error (US − GT)';
if strlength(string(trial_label)) > 0
    ttl = sprintf('%s — %s', ttl, trial_label);
end
title(ax, ttl);
xlim(ax, [min(tx)-0.8, max(tx)+0.8]);
xticks(ax, unique(tx));
grid(ax, 'on');
box(ax, 'off');
local_save(fig, out_path);
out_path = string(out_path);
end


function out_path = local_avg_vs_best(avg_tbl, trial_label, out_path)
if isempty(avg_tbl)
    out_path = "";
    return;
end
avg_abs = abs(double(avg_tbl.delta_err(1)));
best_abs = double(avg_tbl.best_single_abs_delta_err(1));
best_tx = avg_tbl.best_single_tx(1);

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 640 440]);
ax = axes(fig);
b = bar(ax, [1 2], [avg_abs, best_abs], 0.55, 'EdgeColor', 'none');
b.FaceColor = 'flat';
b.CData(1, :) = [0.30 0.47 0.66];
b.CData(2, :) = [0.90 0.53 0.09];
set(ax, 'XTick', [1 2], 'XTickLabel', { ...
    'Simple average', sprintf('Best single (ch %g)', best_tx)});
ylabel(ax, '|Mid \Delta OD error| (mm)');
ttl = 'Simple average vs best single channel';
if strlength(string(trial_label)) > 0
    ttl = sprintf('%s — %s', ttl, trial_label);
end
title(ax, ttl);
grid(ax, 'on');
box(ax, 'off');
yl = ylim(ax);
ylim(ax, [0, max(yl(2), max(avg_abs, best_abs) * 1.15)]);
text(ax, 1, avg_abs, sprintf('  %.3f', avg_abs), ...
    'VerticalAlignment', 'bottom', 'HorizontalAlignment', 'center');
text(ax, 2, best_abs, sprintf('  %.3f', best_abs), ...
    'VerticalAlignment', 'bottom', 'HorizontalAlignment', 'center');
local_save(fig, out_path);
out_path = string(out_path);
end


function ok = local_scored(err_tbl)
if islogical(err_tbl.scored)
    ok = err_tbl.scored;
else
    ok = double(err_tbl.scored) ~= 0;
end
end


function local_save(fig, out_path)
try
    exportgraphics(fig, out_path, 'Resolution', 200);
catch
    try
        print(fig, out_path, '-dpng', '-r200');
    catch
        saveas(fig, out_path);
    end
end
end
