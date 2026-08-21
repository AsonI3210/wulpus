function fig_paths = axsimple_plot_report_all(out_root)
%AXSIMPLE_PLOT_REPORT_ALL Combined report figures from out_simple/*/ CSVs.
%
%   fig_paths = axsimple_plot_report_all()
%   fig_paths = axsimple_plot_report_all(out_root)

if nargin < 1 || isempty(out_root)
    p = axsimple_paths();
    out_root = p.out_root;
end
if ~isfolder(out_root)
    error('axsimple_plot_report_all:missingRoot', 'out_root not found: %s', out_root);
end

d = dir(out_root);
trials = {};
err_all = table();
avg_all = table();
for i = 1:numel(d)
    if ~d(i).isdir || startsWith(d(i).name, '.')
        continue;
    end
    folder = fullfile(out_root, d(i).name);
    err_path = fullfile(folder, 'channel_od_errors.csv');
    avg_path = fullfile(folder, 'simple_average.csv');
    if ~isfile(err_path) || ~isfile(avg_path)
        continue;
    end
    err_tbl = readtable(err_path, 'TextType', 'string');
    avg_tbl = readtable(avg_path, 'TextType', 'string');
    label = local_trial_label(folder, d(i).name);
    n = height(err_tbl);
    err_tbl.trial_id = repmat(string(d(i).name), n, 1);
    err_tbl.trial_label = repmat(string(label), n, 1);
    avg_tbl.trial_id = string(d(i).name);
    avg_tbl.trial_label = string(label);
    if isempty(err_all)
        err_all = err_tbl;
        avg_all = avg_tbl;
    else
        err_all = [err_all; err_tbl]; %#ok<AGROW>
        avg_all = [avg_all; avg_tbl]; %#ok<AGROW>
    end
    trials{end+1} = folder; %#ok<AGROW>
end
if isempty(err_all)
    error('axsimple_plot_report_all:noTrials', ...
        'No channel_od_errors.csv under %s', out_root);
end

fig_dir = fullfile(out_root, 'figures');
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

fig_paths = strings(0, 1);
p = local_grouped_channels(err_all, fullfile(fig_dir, 'per_channel_delta_err.png'));
if strlength(p) > 0
    fig_paths(end+1) = p;
end
p = local_grouped_avg_vs_best(avg_all, fullfile(fig_dir, 'simple_avg_vs_best_single.png'));
if strlength(p) > 0
    fig_paths(end+1) = p;
end

% Also write per-trial copies into each trial figures/ folder
uids = unique(err_all.trial_id, 'stable');
for i = 1:numel(uids)
    sub_err = err_all(err_all.trial_id == uids(i), :);
    sub_avg = avg_all(avg_all.trial_id == uids(i), :);
    trial_fig = fullfile(out_root, char(uids(i)), 'figures');
    extra = axsimple_plot_report(sub_err, sub_avg, trial_fig, char(sub_avg.trial_label(1)));
    fig_paths = [fig_paths; extra(:)]; %#ok<AGROW>
end
end


function label = local_trial_label(folder, name)
label = name;
gt_path = fullfile(folder, 'gt_prediction.csv');
if isfile(gt_path)
    gt = readtable(gt_path);
    if ismember('volume_ml', gt.Properties.VariableNames) && isfinite(gt.volume_ml(1))
        label = sprintf('%.3g mL', gt.volume_ml(1));
        rest = regexprep(name, '(?i)aug\d+-?\d*ml[_-]?', '');
        rest = strrep(rest, '_', ' ');
        rest = strtrim(rest);
        if ~isempty(rest) && ~strcmpi(rest, name)
            label = sprintf('%s (%s)', label, rest);
        end
    end
end
end


function out_path = local_grouped_channels(err_all, out_path)
labels = unique(err_all.trial_label, 'stable');
tx = unique(double(err_all.tx_rx_id), 'stable');
nL = numel(labels);
nT = numel(tx);
Y = nan(nT, nL);
for j = 1:nL
    sub = err_all(err_all.trial_label == labels(j), :);
    ok = local_scored_vec(sub) & isfinite(sub.delta_err);
    sub = sub(ok, :);
    for i = 1:nT
        hit = find(double(sub.tx_rx_id) == tx(i), 1, 'first');
        if ~isempty(hit)
            Y(i, j) = sub.delta_err(hit);
        end
    end
end

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [80 80 900 480]);
ax = axes(fig);
bar(ax, tx, Y, 0.8, 'EdgeColor', 'none');
hold(ax, 'on');
yline(ax, 0, 'k-', 'LineWidth', 1.0);
hold(ax, 'off');
xlabel(ax, 'Receive channel (tx\_rx\_id)');
ylabel(ax, 'Mid \Delta OD error (mm)');
title(ax, 'Per-channel mid \Delta OD error (US − GT)');
legend(ax, cellstr(labels), 'Location', 'best');
xticks(ax, tx);
grid(ax, 'on');
box(ax, 'off');
local_save(fig, out_path);
out_path = string(out_path);
end


function out_path = local_grouped_avg_vs_best(avg_all, out_path)
labels = avg_all.trial_label;
n = height(avg_all);
Y = [abs(double(avg_all.delta_err)), double(avg_all.best_single_abs_delta_err)];

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 100 720 480]);
ax = axes(fig);
b = bar(ax, Y, 0.7, 'EdgeColor', 'none');
b(1).FaceColor = [0.30 0.47 0.66];
b(2).FaceColor = [0.90 0.53 0.09];
set(ax, 'XTick', 1:n, 'XTickLabel', cellstr(labels));
ylabel(ax, '|Mid \Delta OD error| (mm)');
title(ax, 'Simple average vs best single channel');
legend(ax, {'Simple average', 'Best single'}, 'Location', 'best');
grid(ax, 'on');
box(ax, 'off');
local_save(fig, out_path);
out_path = string(out_path);
end


function ok = local_scored_vec(err_tbl)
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
