function summary = chloc_predict(depth_long, fixed_tx)
%CHLOC_PREDICT Min-depth channel per trial vs a fixed hardware channel.
%
%   summary = chloc_predict(depth_long, fixed_tx)
%
%   Min depth uses the selected depth_mm column. Ties pick the leftmost
%   physical slot. Comparison is mid |delta_err| (not a named position).

if nargin < 1 || ~istable(depth_long) || isempty(depth_long)
    error('chloc_predict:badTable', 'depth_long must be a non-empty table');
end
if nargin < 2 || isempty(fixed_tx)
    fixed_tx = 4;
end
fixed_tx = double(fixed_tx(1));
need = {'trial_id', 'tx_rx_id', 'physical_slot', 'depth_mm', 'delta_err'};
for i = 1:numel(need)
    if ~ismember(need{i}, depth_long.Properties.VariableNames)
        error('chloc_predict:missingColumn', 'depth_long missing %s', need{i});
    end
end

uids = unique(string(depth_long.trial_id), 'stable');
n = numel(uids);
trial_id = strings(n, 1);
depth_frame = strings(n, 1);
volume_ml = nan(n, 1);
tube_position = strings(n, 1);
min_depth_tx = nan(n, 1);
min_depth_slot = nan(n, 1);
min_depth_mm = nan(n, 1);
min_depth_abs_delta_err = nan(n, 1);
fixed_slot = repmat(wulpus_physical_slot(fixed_tx), n, 1);
fixed_abs_delta_err = nan(n, 1);
beats_fixed = false(n, 1);
fixed_tx_col = repmat(fixed_tx, n, 1);

has_frame = ismember('depth_frame', depth_long.Properties.VariableNames);
has_vol = ismember('volume_ml', depth_long.Properties.VariableNames);
has_pos = ismember('tube_position', depth_long.Properties.VariableNames);

for i = 1:n
    rows = depth_long(string(depth_long.trial_id) == uids(i), :);
    trial_id(i) = uids(i);
    if has_frame && height(rows) > 0
        depth_frame(i) = string(rows.depth_frame(1));
    end
    if has_vol && height(rows) > 0
        volume_ml(i) = double(rows.volume_ml(1));
    end
    if has_pos && height(rows) > 0
        tube_position(i) = string(rows.tube_position(1));
    end

    ok = isfinite(rows.depth_mm);
    if ~any(ok)
        continue;
    end
    d = rows.depth_mm;
    slot = double(rows.physical_slot);
    d(~ok) = Inf;
    slot(~isfinite(slot)) = Inf;
    min_d = min(d(ok));
    tied = ok & (abs(d - min_d) <= 1e-12);
    % leftmost physical slot among ties
    [~, k] = min(slot + (~tied) * 1e6);
    min_depth_tx(i) = double(rows.tx_rx_id(k));
    min_depth_slot(i) = double(rows.physical_slot(k));
    min_depth_mm(i) = double(rows.depth_mm(k));
    min_depth_abs_delta_err(i) = abs(double(rows.delta_err(k)));

    fix_hit = find(double(rows.tx_rx_id) == fixed_tx, 1, 'first');
    if ~isempty(fix_hit)
        fixed_abs_delta_err(i) = abs(double(rows.delta_err(fix_hit)));
    end
    beats_fixed(i) = isfinite(min_depth_abs_delta_err(i)) ...
        && isfinite(fixed_abs_delta_err(i)) ...
        && min_depth_abs_delta_err(i) < fixed_abs_delta_err(i);
end

summary = table(trial_id, depth_frame, volume_ml, tube_position, ...
    min_depth_tx, min_depth_slot, min_depth_mm, min_depth_abs_delta_err, ...
    fixed_tx_col, fixed_slot, fixed_abs_delta_err, beats_fixed, ...
    'VariableNames', { ...
        'trial_id', 'depth_frame', 'volume_ml', 'tube_position', ...
        'min_depth_tx', 'min_depth_slot', 'min_depth_mm', ...
        'min_depth_abs_delta_err', 'fixed_tx', 'fixed_slot', ...
        'fixed_abs_delta_err', 'beats_fixed'});
end
