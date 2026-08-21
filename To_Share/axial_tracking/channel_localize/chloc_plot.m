function fig_paths = chloc_plot(depth_long, summary, out_root)
%CHLOC_PLOT Depth overlay (all trials) plus per-trial Δ-error and amplitude.
%
%   fig_paths = chloc_plot(depth_long, summary, out_root)
%
%   Overlay: out_root/figures/depth_vs_channel_overlay.png
%   Per trial: out_root/<trial_id>/delta_err_vs_channel.png
%              out_root/<trial_id>/amp_vs_channel.png (if any finite amp)

if nargin < 3 || isempty(out_root)
    error('chloc_plot:missingOut', 'out_root is required');
end
if nargin < 2
    summary = table();
end
if ~istable(depth_long) || isempty(depth_long)
    fig_paths = strings(0, 1);
    return;
end

fig_dir = fullfile(out_root, 'figures');
if ~isfolder(fig_dir)
    mkdir(fig_dir);
end

fig_paths = strings(0, 1);
p = local_plot_overlay(depth_long, summary, ...
    fullfile(fig_dir, 'depth_vs_channel_overlay.png'));
if strlength(p) > 0
    fig_paths(end+1) = p; %#ok<AGROW>
end

uids = unique(string(depth_long.trial_id), 'stable');
for i = 1:numel(uids)
    rows = depth_long(string(depth_long.trial_id) == uids(i), :);
    min_slot = local_min_slot(summary, uids(i), rows);
    trial_dir = fullfile(out_root, char(uids(i)));
    if ~isfolder(trial_dir)
        mkdir(trial_dir);
    end
    p = local_plot_delta_err(rows, min_slot, uids(i), ...
        fullfile(trial_dir, 'delta_err_vs_channel.png'));
    if strlength(p) > 0
        fig_paths(end+1) = p; %#ok<AGROW>
    end
    p = local_plot_amp(rows, min_slot, uids(i), ...
        fullfile(trial_dir, 'amp_vs_channel.png'));
    if strlength(p) > 0
        fig_paths(end+1) = p; %#ok<AGROW>
    end
end
end


function out_path = local_plot_overlay(depth_long, summary, out_path)
uids = unique(string(depth_long.trial_id), 'stable');
n = numel(uids);
if n < 1
    out_path = "";
    return;
end

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [80 80 920 520]);
ax = axes(fig);
hold(ax, 'on');
cols = local_colors(n);
leg = cell(n, 1);
any_line = false;
for i = 1:n
    rows = depth_long(string(depth_long.trial_id) == uids(i), :);
    [slot, depth, tx] = local_sorted_profile(rows, 'depth_mm'); %#ok<ASGLU>
    ok = isfinite(slot) & isfinite(depth);
    if ~any(ok)
        continue;
    end
    any_line = true;
    plot(ax, slot(ok), depth(ok), '-o', ...
        'Color', cols(i, :), 'LineWidth', 1.4, 'MarkerSize', 5, ...
        'MarkerFaceColor', cols(i, :));
    min_slot = local_min_slot(summary, uids(i), rows);
    if isfinite(min_slot)
        hit = find(abs(slot - min_slot) < 1e-9 & ok, 1, 'first');
        if ~isempty(hit)
            plot(ax, slot(hit), depth(hit), 'o', ...
                'Color', cols(i, :), 'MarkerSize', 10, ...
                'LineWidth', 1.6, 'MarkerFaceColor', cols(i, :), ...
                'HandleVisibility', 'off');
        end
    end
    leg{i} = char(uids(i));
end
hold(ax, 'off');
if ~any_line
    close(fig);
    out_path = "";
    return;
end
local_slot_axis(ax);
ylabel(ax, 'First-wall depth (mm)');
title(ax, 'Top-outer gated depth vs channel (physical order)');
grid(ax, 'on');
box(ax, 'off');
keep = ~cellfun(@isempty, leg);
if any(keep)
    legend(ax, leg(keep), 'Location', 'best', 'Interpreter', 'none');
end
local_save(fig, out_path);
out_path = string(out_path);
end


function out_path = local_plot_delta_err(rows, min_slot, trial_id, out_path)
if ~ismember('delta_err', rows.Properties.VariableNames)
    out_path = "";
    return;
end
[slot, y, tx] = local_sorted_profile(rows, 'delta_err'); %#ok<ASGLU>
ok = isfinite(slot) & isfinite(y);
if ~any(ok)
    out_path = "";
    return;
end

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [100 80 780 440]);
ax = axes(fig);
plot(ax, slot(ok), y(ok), '-o', 'LineWidth', 1.5, 'MarkerSize', 6, ...
    'Color', [0.30 0.47 0.66], 'MarkerFaceColor', [0.30 0.47 0.66]);
hold(ax, 'on');
yline(ax, 0, 'k-', 'LineWidth', 1.0);
if isfinite(min_slot)
    xline(ax, min_slot, '--', 'Color', [0.80 0.35 0.10], 'LineWidth', 1.3);
end
hold(ax, 'off');
local_slot_axis(ax);
ylabel(ax, 'Mid \Delta OD error (mm)');
title(ax, sprintf('Mid delta OD error vs channel — %s', trial_id), ...
    'Interpreter', 'none');
grid(ax, 'on');
box(ax, 'off');
if isfinite(min_slot)
    legend(ax, {'\Delta error', 'min-depth slot'}, 'Location', 'best');
end
local_save(fig, out_path);
out_path = string(out_path);
end


function out_path = local_plot_amp(rows, min_slot, trial_id, out_path)
if ~ismember('amp', rows.Properties.VariableNames)
    out_path = "";
    return;
end
[slot, y, tx] = local_sorted_profile(rows, 'amp'); %#ok<ASGLU>
ok = isfinite(slot) & isfinite(y);
if ~any(ok)
    out_path = "";
    return;
end

fig = figure('Color', 'w', 'Visible', 'on', 'Position', [120 80 780 440]);
ax = axes(fig);
plot(ax, slot(ok), y(ok), '-o', 'LineWidth', 1.5, 'MarkerSize', 6, ...
    'Color', [0.55 0.35 0.60], 'MarkerFaceColor', [0.55 0.35 0.60]);
hold(ax, 'on');
if isfinite(min_slot)
    xline(ax, min_slot, '--', 'Color', [0.80 0.35 0.10], 'LineWidth', 1.3);
end
hold(ax, 'off');
local_slot_axis(ax);
ylabel(ax, 'Envelope amplitude at gated depth');
title(ax, sprintf('First-wall amplitude vs channel (supporting) — %s', ...
    trial_id), 'Interpreter', 'none');
grid(ax, 'on');
box(ax, 'off');
if isfinite(min_slot)
    legend(ax, {'amplitude', 'min-depth slot'}, 'Location', 'best');
end
local_save(fig, out_path);
out_path = string(out_path);
end


function [slot, y, tx] = local_sorted_profile(rows, col)
slot = double(rows.physical_slot);
tx = double(rows.tx_rx_id);
y = nan(height(rows), 1);
if ismember(col, rows.Properties.VariableNames)
    y = double(rows.(col));
end
[slot, ord] = sort(slot);
y = y(ord);
tx = tx(ord);
end


function min_slot = local_min_slot(summary, trial_id, rows)
min_slot = NaN;
if istable(summary) && ~isempty(summary) ...
        && ismember('trial_id', summary.Properties.VariableNames) ...
        && ismember('min_depth_slot', summary.Properties.VariableNames)
    hit = find(string(summary.trial_id) == string(trial_id), 1, 'first');
    if ~isempty(hit)
        min_slot = double(summary.min_depth_slot(hit));
        return;
    end
end
ok = isfinite(rows.depth_mm) & isfinite(rows.physical_slot);
if ~any(ok)
    return;
end
d = rows.depth_mm;
slot = double(rows.physical_slot);
d(~ok) = Inf;
slot(~ok) = Inf;
min_d = min(d(ok));
tied = ok & (abs(d - min_d) <= 1e-12);
[~, k] = min(slot + (~tied) * 1e6);
min_slot = double(rows.physical_slot(k));
end


function local_slot_axis(ax)
% Physical slot 0..7; ticks labeled with hardware IDs left -> right.
ids = [4, 3, 5, 2, 6, 1, 7, 0];
xlim(ax, [-0.4, 7.4]);
xticks(ax, 0:7);
xticklabels(ax, string(ids));
xlabel(ax, 'Physical slot (left \rightarrow right), labeled by tx\_rx\_id');
end


function cols = local_colors(n)
if n <= 7
    cols = lines(n);
else
    cols = hsv(n);
end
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
