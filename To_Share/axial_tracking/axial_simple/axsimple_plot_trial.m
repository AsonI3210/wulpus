function fig_paths = axsimple_plot_trial(err_tbl, pred, avg_tbl, incremental, fig_dir)
%AXSIMPLE_PLOT_TRIAL Figures for one trial (Steps 1, 2, 3, 5).

if nargin < 5 || isempty(fig_dir)
    error('axsimple_plot_trial:missingFigDir', 'fig_dir is required');
end
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

fig_paths = strings(0, 1);

p = local_plot_step1(err_tbl, pred, fullfile(fig_dir, 'step1_gt_vs_us.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end
p = local_plot_step2(err_tbl, fullfile(fig_dir, 'step2_channel_errors.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end
p = local_plot_step3(err_tbl, avg_tbl, fullfile(fig_dir, 'step3_simple_average.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end
extra = axsimple_plot_report(err_tbl, avg_tbl, fig_dir, '');
fig_paths = [fig_paths; extra(:)]; %#ok<AGROW>
p = local_plot_step5(incremental, fullfile(fig_dir, 'step5_greedy_od.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end
end


function out_path = local_plot_step1(err_tbl, pred, out_path)
V_ml = pred.volume_ml(1);
params = axsimple_gt_params();
params.l_m = pred.l_m(1);
V_curve = linspace(0, max(20, V_ml), 161);
gtc = axsimple_gt_model(V_curve, params);
dOD = gtc.od_mm - gtc.od_mm(1);

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [80 80 1100 420]);
tl = tiledlayout(fig, 1, 2, 'Padding', 'compact', 'TileSpacing', 'compact');

ax1 = nexttile(tl);
plot(ax1, V_curve, dOD, 'LineWidth', 1.6); hold(ax1, 'on');
plot(ax1, V_ml, pred.gt_delta_od(1), 'o', 'MarkerSize', 9, 'LineWidth', 1.5);
xlabel(ax1, 'V_{inj} [mL]');
ylabel(ax1, '\Delta OD [mm]');
title(ax1, sprintf('Model \\Delta OD (l = %.2f m)', params.l_m));
legend(ax1, {'model', sprintf('this trial V=%.3g', V_ml)}, 'Location', 'best');
grid(ax1, 'on'); hold(ax1, 'off');

ax2 = nexttile(tl);
tx = err_tbl.tx_rx_id;
us = err_tbl.us_delta;
us(~err_tbl.scored) = NaN;
bar(ax2, tx, us); hold(ax2, 'on');
yline(ax2, pred.gt_delta_od(1), '--', 'LineWidth', 1.4);
leg = {'US \Delta OD', 'GT \Delta OD'};
if isfinite(pred.us_delta_median(1))
    yline(ax2, pred.us_delta_median(1), ':', 'LineWidth', 1.4);
    leg{end+1} = 'US median'; %#ok<AGROW>
end
hold(ax2, 'off');
xlabel(ax2, 'tx\_rx\_id');
ylabel(ax2, '\Delta OD [mm]');
title(ax2, 'US channel \Delta OD vs GT');
legend(ax2, leg, 'Location', 'best');
grid(ax2, 'on');

local_save(fig, out_path);
out_path = string(out_path);
end


function out_path = local_plot_step2(err_tbl, out_path)
scored = err_tbl(err_tbl.scored & isfinite(err_tbl.delta_err), :);
if isempty(scored)
    out_path = "";
    return;
end
fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 720 420]);
ax = axes(fig);
bar(ax, scored.tx_rx_id, scored.delta_err);
yline(ax, 0, 'k-');
xlabel(ax, 'tx\_rx\_id');
ylabel(ax, '\Delta OD error [mm]');
title(ax, 'Step 2: per-channel mid \Delta OD error (US − GT)');
grid(ax, 'on');
local_save(fig, out_path);
out_path = string(out_path);
end


function out_path = local_plot_step3(err_tbl, avg_tbl, out_path)
scored = err_tbl(err_tbl.scored & isfinite(err_tbl.us_delta), :);
if isempty(scored)
    out_path = "";
    return;
end
fig = figure('Color', 'w', 'Visible', 'on', 'Position', [120 120 720 420]);
ax = axes(fig);
bar(ax, scored.tx_rx_id, scored.us_delta); hold(ax, 'on');
yline(ax, avg_tbl.gt_delta(1), '--', 'LineWidth', 1.5);
yline(ax, avg_tbl.us_delta_hat(1), '-', 'LineWidth', 1.5);
hold(ax, 'off');
xlabel(ax, 'tx\_rx\_id');
ylabel(ax, '\Delta OD [mm]');
title(ax, sprintf('Step 3: simple average = %.3f mm  (GT = %.3f mm)', ...
    avg_tbl.us_delta_hat(1), avg_tbl.gt_delta(1)));
legend(ax, {'channels', 'GT \Delta OD', 'simple average'}, 'Location', 'best');
grid(ax, 'on');
local_save(fig, out_path);
out_path = string(out_path);
end


function out_path = local_plot_step5(incremental, out_path)
if isempty(incremental)
    out_path = "";
    return;
end
fig = figure('Color', 'w', 'Visible', 'on', 'Position', [140 140 720 420]);
ax = axes(fig);
plot(ax, incremental.k, abs(incremental.delta_err), '-o', 'LineWidth', 1.5);
hold(ax, 'on');
sel = incremental.greedy_selected;
if any(sel)
    k_stop = max(incremental.k(sel));
    xline(ax, k_stop, '--', 'LineWidth', 1.3);
end
hold(ax, 'off');
rb = 'delta_err';
if ismember('rank_by', incremental.Properties.VariableNames)
    rb = char(string(incremental.rank_by(1)));
end
if strcmp(rb, 'delta_err')
    xlab = 'k (channels ranked by |\Delta OD error|)';
    ttl = 'Step 5: greedy stop (ranked by |error|)';
else
    xlab = sprintf('k (channels ranked by %s)', rb);
    ttl = sprintf('Step 5: greedy stop (ranked by %s)', rb);
end
xlabel(ax, xlab);
ylabel(ax, '|fused \Delta OD error| [mm]');
title(ax, ttl);
grid(ax, 'on');
if any(sel)
    legend(ax, {'|error| vs k', sprintf('greedy stop k=%g', k_stop)}, ...
        'Location', 'best');
end
local_save(fig, out_path);
out_path = string(out_path);
end


function local_save(fig, out_path)
try
    exportgraphics(fig, out_path, 'Resolution', 150);
catch
    try
        print(fig, out_path, '-dpng', '-r150');
    catch
        saveas(fig, out_path);
    end
end
end
