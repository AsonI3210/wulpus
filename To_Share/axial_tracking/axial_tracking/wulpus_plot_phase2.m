function fig_paths = wulpus_plot_phase2(err_tbl, combo_err, win_rate, fig_dir, params)
%WULPUS_PLOT_PHASE2 Mid-error figures split by metric (raw + combinations).
%
%   fig_paths = wulpus_plot_phase2(err_tbl, combo_err, win_rate, fig_dir)
%   fig_paths = wulpus_plot_phase2(err_tbl, combo_err, win_rate, fig_dir, params)

if nargin < 4 || isempty(fig_dir)
    error('wulpus_plot_phase2:missingFigDir', 'fig_dir is required');
end
if nargin < 5 || isempty(params)
    params = wulpus_tube_gt_params();
end
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

fig_paths = strings(0, 1);
metrics = ["od", "id", "top_thickness", "bottom_thickness"];

% --- 1) Per-channel mid delta_err (4 panels) ---
p = local_plot_channel_by_metric(err_tbl, 'delta_err', metrics, ...
    'Mid \Delta error by channel', fullfile(fig_dir, 'per_channel_delta_err.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end

% --- 2) Per-channel mid abs_err (4 panels) ---
p = local_plot_channel_by_metric(err_tbl, 'abs_err', metrics, ...
    'Mid absolute error by channel', fullfile(fig_dir, 'per_channel_abs_err.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end

% --- 3) Combinations mid delta_err (4 panels) ---
p = local_plot_combo_by_metric(combo_err, 'delta_err', metrics, ...
    'Combinations mid \Delta error', fullfile(fig_dir, 'combo_delta_err_by_metric.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end

% --- 4) Combinations mid abs_err (4 panels) ---
p = local_plot_combo_by_metric(combo_err, 'abs_err', metrics, ...
    'Combinations mid absolute error', fullfile(fig_dir, 'combo_abs_err_by_metric.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end

% --- 5) Win-rate bars ---
p = local_plot_win_rate(win_rate, fullfile(fig_dir, 'combo_win_rate.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end

% --- 6) GT curve vs combination absolute estimates ---
extra = wulpus_plot_combo_vs_gt(err_tbl, combo_err, params, fig_dir);
for i = 1:numel(extra)
    if strlength(extra(i)) > 0
        fig_paths(end+1) = extra(i); %#ok<AGROW>
    end
end
end


function out_path = local_plot_channel_by_metric(err_tbl, err_col, metrics, title_str, out_path)
out_path = "";
if isempty(err_tbl) || ~ismember(err_col, err_tbl.Properties.VariableNames)
    return;
end
mid = err_tbl(err_tbl.checkpoint == "mid", :);
if isempty(mid)
    return;
end
mid.metric = string(mid.metric);
mid.tx_rx_id = double(mid.tx_rx_id);

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [80 80 1200 700]);
tl = tiledlayout(fig, 2, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
for m = 1:numel(metrics)
    ax = nexttile(tl);
    sub = mid(mid.metric == metrics(m), :);
    if isempty(sub)
        axis(ax, 'off');
        title(ax, sprintf('%s (no data)', metrics(m)));
        continue;
    end
    local_box_or_bar(ax, sub.tx_rx_id, sub.(err_col));
    title(ax, sprintf('%s | %s', title_str, metrics(m)));
    xlabel(ax, 'tx\_rx\_id');
    ylabel(ax, strrep(err_col, '_', '\_'));
    grid(ax, 'on');
end
local_save_fig(fig, out_path);
drawnow;
out_path = string(out_path);
end


function out_path = local_plot_combo_by_metric(combo_err, err_col, metrics, title_str, out_path)
out_path = "";
if isempty(combo_err)
    return;
end
if ~ismember(err_col, combo_err.Properties.VariableNames)
    % Older combo tables may lack abs_err
    if err_col == "abs_err"
        return;
    end
end

rows = combo_err(~combo_err.is_oracle, :);
if isempty(rows)
    return;
end

% Synthetic best_single from best_single_delta_err / channel abs when available
[~, ia] = unique(rows(:, {'trial_id', 'metric'}), 'rows', 'stable');
bs = rows(ia, :);
bs.strategy = repmat("best_single", height(bs), 1);
if err_col == "delta_err"
    bs.(err_col) = bs.best_single_delta_err;
elseif ismember('best_single_abs_err', bs.Properties.VariableNames)
    bs.(err_col) = bs.best_single_abs_err;
else
    bs.(err_col) = nan(height(bs), 1);
end
bs.beats_best_single = false(height(bs), 1);
bs.is_oracle = false(height(bs), 1);
plot_tbl = [rows; bs];

oracle = combo_err(combo_err.is_oracle, :);
if ~isempty(oracle)
    plot_tbl = [plot_tbl; oracle];
end

plot_tbl.metric = string(plot_tbl.metric);
plot_tbl.strategy = string(plot_tbl.strategy);
strat_order = ["best_single", "simple_avg", "best_snr", "snr_weighted", ...
    "best_p2p", "best_prominence", "best_gate_snr", ...
    "fixed_location", "agreement", "oracle_best"];

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [80 80 1200 700]);
tl = tiledlayout(fig, 2, 2, 'Padding', 'compact', 'TileSpacing', 'compact');
for m = 1:numel(metrics)
    ax = nexttile(tl);
    sub = plot_tbl(plot_tbl.metric == metrics(m), :);
    if isempty(sub) || ~ismember(err_col, sub.Properties.VariableNames)
        axis(ax, 'off');
        title(ax, sprintf('%s (no data)', metrics(m)));
        continue;
    end
    % Stable strategy order for ticks; keep any extras the user enabled
    present = intersect(strat_order, unique(sub.strategy), 'stable');
    extra = setdiff(unique(sub.strategy), strat_order, 'stable');
    present = [present(:); extra(:)];
    y = nan(numel(present), 1);
    for i = 1:numel(present)
        block = sub(sub.strategy == present(i), :);
        vals = block.(err_col);
        vals = vals(isfinite(vals));
        if ~isempty(vals)
            y(i) = mean(vals);  % one-trial -> single value; multi-trial -> mean
        end
    end
    local_bar_labeled(ax, present, y);
    title(ax, sprintf('%s | %s', title_str, metrics(m)));
    ylabel(ax, strrep(err_col, '_', '\_'));
    grid(ax, 'on');
end
local_save_fig(fig, out_path);
drawnow;
out_path = string(out_path);
end


function out_path = local_plot_win_rate(win_rate, out_path)
out_path = "";
if isempty(win_rate)
    return;
end
fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 1000 500]);
metrics = unique(string(win_rate.metric), 'stable');
tl = tiledlayout(fig, 1, numel(metrics), 'Padding', 'compact', 'TileSpacing', 'compact');
for i = 1:numel(metrics)
    ax = nexttile(tl);
    sub = win_rate(string(win_rate.metric) == metrics(i), :);
    names = string(sub.strategy);
    vals = double(sub.win_rate);
    vals(~isfinite(vals)) = 0;
    bar(ax, vals, 0.7, 'FaceColor', [0.2 0.45 0.75]);
    ylim(ax, [0 1.05]);
    set(ax, 'XTick', 1:numel(names), 'XTickLabel', cellstr(names));
    xtickangle(ax, 30);
    title(ax, sprintf('Win rate | %s', metrics(i)));
    ylabel(ax, 'P(beats best single)');
    grid(ax, 'on');
    for k = 1:numel(vals)
        text(ax, k, vals(k) + 0.03, sprintf('%.2f', vals(k)), ...
            'HorizontalAlignment', 'center', 'FontSize', 8);
    end
end
local_save_fig(fig, out_path);
drawnow;
out_path = string(out_path);
end


function local_box_or_bar(ax, tx_ids, vals)
tx_ids = double(tx_ids(:));
vals = double(vals(:));
mask = isfinite(vals) & isfinite(tx_ids);
tx_ids = tx_ids(mask);
vals = vals(mask);
if isempty(vals)
    axis(ax, 'off');
    return;
end
[u, ~, ~] = unique(tx_ids, 'stable');
if numel(u) == numel(vals)
    % One value per channel (typical single trial)
    bar(ax, u, vals, 0.7, 'FaceColor', [0.2 0.45 0.75]);
    set(ax, 'XTick', u);
else
    try
        boxchart(ax, categorical(tx_ids), vals);
    catch
        axes(ax); %#ok<LAXES>
        boxplot(vals, tx_ids);
    end
end
end


function local_bar_labeled(ax, names, vals)
names = string(names(:));
vals = double(vals(:));
x = 1:numel(names);
bar(ax, x, vals, 0.7, 'FaceColor', [0.2 0.45 0.75]);
set(ax, 'XTick', x, 'XTickLabel', cellstr(names));
xtickangle(ax, 30);
for i = 1:numel(vals)
    if isfinite(vals(i))
        text(ax, i, vals(i), sprintf('%.3g', vals(i)), ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
            'FontSize', 7);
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
