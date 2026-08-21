function fig_paths = wulpus_plot_combo_vs_gt(err_tbl, combo_err, params, fig_dir)
%WULPUS_PLOT_COMBO_VS_GT GT model curves with combination absolute estimates.
%
%   fig_paths = wulpus_plot_combo_vs_gt(err_tbl, combo_err, params, fig_dir)
%
%   Three figures (OD, ID, thickness/width):
%     - GT absolute size vs injected volume
%     - Per-trial combination estimates as markers at that trial's volume
%
%   Absolute estimate for a strategy:
%     us_abs_hat = mean(finite start US) + us_delta_hat

if nargin < 4 || isempty(fig_dir)
    error('wulpus_plot_combo_vs_gt:missingFigDir', 'fig_dir is required');
end
if nargin < 3 || isempty(params)
    params = wulpus_tube_gt_params();
end
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

fig_paths = strings(0, 1);
if isempty(err_tbl) || isempty(combo_err)
    return;
end

specs = { ...
    "od", "od_mm", "OD", "combo_vs_gt_od.png"; ...
    "id", "id_mm", "ID", "combo_vs_gt_id.png"; ...
    "thickness", "thickness_mm", "Thickness (width)", "combo_vs_gt_thickness.png"};

V = linspace(0, max(15, max(err_tbl.volume_ml(isfinite(err_tbl.volume_ml)), [], 'omitnan')), 151);
gt = wulpus_tube_gt_model(V, params);

for s = 1:size(specs, 1)
    metric_key = specs{s, 1};
    gt_field = specs{s, 2};
    title_name = specs{s, 3};
    fname = specs{s, 4};

    p = local_one_metric(err_tbl, combo_err, V, gt.(gt_field), ...
        metric_key, title_name, params, fullfile(fig_dir, fname));
    if strlength(p) > 0
        fig_paths(end+1) = p; %#ok<AGROW>
    end
end
end


function out_path = local_one_metric(err_tbl, combo_err, V, gt_y, metric_key, title_name, params, out_path)
out_path = "";

if metric_key == "thickness"
    metrics = ["top_thickness", "bottom_thickness"];
else
    metrics = string(metric_key);
end

pts = local_strategy_abs_points(err_tbl, combo_err, metrics);
if isempty(pts)
    return;
end

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 900 550]);
ax = axes(fig);
plot(ax, V, gt_y, 'k-', 'LineWidth', 2, 'DisplayName', 'GT model');
hold(ax, 'on');

strategies = unique(string(pts.strategy), 'stable');
markers = {'o', 's', 'd', '^', 'v', '>', '<', 'p', 'h'};
for i = 1:numel(strategies)
    sub = pts(pts.strategy == strategies(i), :);
    mk = markers{1 + mod(i - 1, numel(markers))};
    if metric_key == "thickness" && ismember('metric', sub.Properties.VariableNames)
        tops = sub(sub.metric == "top_thickness", :);
        bots = sub(sub.metric == "bottom_thickness", :);
        if ~isempty(tops)
            scatter(ax, tops.volume_ml, tops.us_abs_hat, 54, mk, 'filled', ...
                'DisplayName', sprintf('%s (top)', strategies(i)));
        end
        if ~isempty(bots)
            scatter(ax, bots.volume_ml, bots.us_abs_hat, 54, mk, ...
                'DisplayName', sprintf('%s (bottom)', strategies(i)));
        end
    else
        scatter(ax, sub.volume_ml, sub.us_abs_hat, 64, mk, 'filled', ...
            'DisplayName', char(strategies(i)));
    end
end
hold(ax, 'off');

xlabel(ax, 'V_{inj} [mL]');
ylabel(ax, 'Size [mm]');
title(ax, sprintf('%s: GT vs combination estimates (l=%.2f m)', title_name, params.l_m));
legend(ax, 'Location', 'best');
grid(ax, 'on');

local_save_fig(fig, out_path);
drawnow;
out_path = string(out_path);
end


function pts = local_strategy_abs_points(err_tbl, combo_err, metrics)
% Prefer combo us_abs_hat when present; else mean(start) + us_delta_hat
pts = table();
combo_err.strategy = string(combo_err.strategy);
combo_err.metric = string(combo_err.metric);
combo_err.trial_id = string(combo_err.trial_id);
err_tbl.trial_id = string(err_tbl.trial_id);
err_tbl.metric = string(err_tbl.metric);
err_tbl.checkpoint = string(err_tbl.checkpoint);
has_abs_hat = ismember('us_abs_hat', combo_err.Properties.VariableNames);

trial_ids = unique(combo_err.trial_id, 'stable');
for t = 1:numel(trial_ids)
    tid = trial_ids(t);
    for m = 1:numel(metrics)
        metric = metrics(m);
        block = combo_err(combo_err.trial_id == tid & combo_err.metric == metric, :);
        if isempty(block)
            continue;
        end
        vol = block.volume_ml(1);

        start_mean = NaN;
        start_rows = err_tbl( ...
            err_tbl.trial_id == tid & ...
            err_tbl.checkpoint == "start" & ...
            err_tbl.metric == metric, :);
        if ~isempty(start_rows)
            sa = start_rows.us_abs;
            sa = sa(isfinite(sa));
            if ~isempty(sa)
                start_mean = mean(sa);
            end
        end

        for i = 1:height(block)
            if has_abs_hat && isfinite(block.us_abs_hat(i))
                hat_a = block.us_abs_hat(i);
            elseif isfinite(block.us_delta_hat(i)) && isfinite(start_mean)
                hat_a = start_mean + block.us_delta_hat(i);
            else
                continue;
            end
            row = table( ...
                tid, metric, string(block.strategy(i)), vol, hat_a, ...
                'VariableNames', {'trial_id', 'metric', 'strategy', 'volume_ml', 'us_abs_hat'});
            if isempty(pts)
                pts = row;
            else
                pts = [pts; row]; %#ok<AGROW>
            end
        end
    end
end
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
