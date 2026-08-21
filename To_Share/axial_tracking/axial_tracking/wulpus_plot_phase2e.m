function fig_paths = wulpus_plot_phase2e(inc_long, inc_summary, by_channel, fig_dir)
%WULPUS_PLOT_PHASE2E Incremental aperture and repeatability figures.
%
%   fig_paths = wulpus_plot_phase2e(inc_long, inc_summary, by_channel, fig_dir)

if nargin < 4 || isempty(fig_dir)
    error('wulpus_plot_phase2e:missingFigDir', 'fig_dir is required');
end
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

fig_paths = strings(0, 1);

p = local_plot_incremental(inc_summary, inc_long, ...
    fullfile(fig_dir, 'incremental_channel_count.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end

p = local_plot_repeatability(by_channel, ...
    fullfile(fig_dir, 'repeatability_std_by_channel.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end
end


function out_path = local_plot_incremental(inc_summary, inc_long, save_path)
out_path = "";
if isempty(inc_summary) && isempty(inc_long)
    return;
end

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 1000 600]);

if ~isempty(inc_summary)
    metrics = unique(string(inc_summary.metric), 'stable');
    positions = unique(string(inc_summary.tube_position), 'stable');
    if numel(positions) <= 1
        positions = "";
    end
    tl = tiledlayout(fig, max(1, numel(metrics)), max(1, numel(positions)), ...
        'Padding', 'compact', 'TileSpacing', 'compact');
    for mi = 1:numel(metrics)
        for pi = 1:numel(positions)
            ax = nexttile(tl);
            if positions(pi) == ""
                sub = inc_summary(inc_summary.metric == metrics(mi), :);
                ttl = sprintf('RMSE vs k | %s', metrics(mi));
            else
                sub = inc_summary(inc_summary.metric == metrics(mi) ...
                    & string(inc_summary.tube_position) == positions(pi), :);
                ttl = sprintf('RMSE vs k | %s | pos=%s', metrics(mi), positions(pi));
            end
            if isempty(sub)
                axis(ax, 'off');
                continue;
            end
            vols = unique(sub.volume_ml(~isnan(sub.volume_ml)), 'stable');
            hold(ax, 'on');
            if isempty(vols)
                [~, ord] = sort(sub.k);
                plot(ax, sub.k(ord), sub.rmse_delta_err(ord), '-o', 'LineWidth', 1.3);
            else
                for v = 1:numel(vols)
                    s2 = sub(sub.volume_ml == vols(v), :);
                    [~, ord] = sort(s2.k);
                    plot(ax, s2.k(ord), s2.rmse_delta_err(ord), '-o', 'LineWidth', 1.3, ...
                        'DisplayName', sprintf('V=%.3g', vols(v)));
                end
                legend(ax, 'Location', 'best');
            end
            hold(ax, 'off');
            xlabel(ax, 'Channels k (oracle-ranked)');
            ylabel(ax, 'RMSE \Delta err [mm]');
            title(ax, ttl);
            grid(ax, 'on');
        end
    end
elseif ~isempty(inc_long)
    ax = axes(fig);
    local_boxchart(ax, categorical(inc_long.k), abs(inc_long.delta_err));
    xlabel(ax, 'k');
    ylabel(ax, '|delta\_err|');
    title(ax, 'Incremental |delta\_err| vs k');
    grid(ax, 'on');
end

local_save_fig(fig, save_path);
drawnow;
out_path = string(save_path);
end


function out_path = local_plot_repeatability(by_channel, save_path)
out_path = "";
if isempty(by_channel)
    return;
end

by_channel.tx_rx_id = categorical(by_channel.tx_rx_id);
by_channel.metric = string(by_channel.metric);
positions = unique(string(by_channel.tube_position), 'stable');
metrics = unique(by_channel.metric, 'stable');

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 1000 600]);
if numel(positions) > 1
    tl = tiledlayout(fig, numel(metrics), numel(positions), ...
        'Padding', 'compact', 'TileSpacing', 'compact');
    for mi = 1:numel(metrics)
        for pi = 1:numel(positions)
            ax = nexttile(tl);
            sub = by_channel(by_channel.metric == metrics(mi) ...
                & string(by_channel.tube_position) == positions(pi), :);
            if isempty(sub)
                axis(ax, 'off');
                continue;
            end
            local_box_or_bar(ax, sub.tx_rx_id, sub.std_delta_err);
            title(ax, sprintf('std \\Delta err | %s | %s', metrics(mi), positions(pi)));
            xlabel(ax, 'tx\_rx\_id');
            ylabel(ax, 'std delta\_err');
            grid(ax, 'on');
        end
    end
else
    tl = tiledlayout(fig, 1, numel(metrics), 'Padding', 'compact', 'TileSpacing', 'compact');
    for mi = 1:numel(metrics)
        ax = nexttile(tl);
        sub = by_channel(by_channel.metric == metrics(mi), :);
        local_box_or_bar(ax, sub.tx_rx_id, sub.std_delta_err);
        title(ax, sprintf('Repeatability std \\Delta err | %s', metrics(mi)));
        xlabel(ax, 'tx\_rx\_id');
        ylabel(ax, 'std delta\_err');
        grid(ax, 'on');
    end
end

local_save_fig(fig, save_path);
drawnow;
out_path = string(save_path);
end


function local_box_or_bar(ax, cats, vals)
% One value per channel category -> bar; else boxchart
vals = double(vals);
vals(~isfinite(vals)) = 0;
u = categories(cats);
if numel(u) == numel(cats)
    x = 1:numel(vals);
    bar(ax, x, vals, 0.7, 'FaceColor', [0.2 0.45 0.75]);
    set(ax, 'XTick', x, 'XTickLabel', cellstr(string(cats)));
    ylim(ax, [min(0, min(vals)) - 0.05, max(vals) + 0.1 + eps]);
else
    try
        boxchart(ax, cats, vals);
    catch
        axes(ax); %#ok<LAXES>
        boxplot(vals, cats);
    end
end
end


function local_boxchart(ax, cats, vals)
try
    boxchart(ax, cats, vals);
catch
    axes(ax); %#ok<LAXES>
    boxplot(vals, cats);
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
