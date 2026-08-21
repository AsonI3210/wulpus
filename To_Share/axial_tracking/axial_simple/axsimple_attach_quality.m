function err_tbl = axsimple_attach_quality(err_tbl, tracks, mid_frame)
%AXSIMPLE_ATTACH_QUALITY Mid-frame mean of peak-quality scores per channel.
%
%   Averages the four wall scores (top_outer / top_inner / bottom_inner /
%   bottom_outer) at mid_frame. Missing columns stay NaN.

if nargin < 2
    error('axsimple_attach_quality:missingArgs', 'err_tbl and tracks are required');
end
if nargin < 3 || isempty(mid_frame)
    error('axsimple_attach_quality:missingMid', 'mid_frame is required');
end

n = height(err_tbl);
p2p = nan(n, 1);
prominence = nan(n, 1);
gate_snr = nan(n, 1);

if ~istable(tracks) || height(tracks) == 0
    err_tbl.p2p = p2p;
    err_tbl.prominence = prominence;
    err_tbl.gate_snr = gate_snr;
    return;
end

frame_col = local_frame_column(tracks);
vars = string(tracks.Properties.VariableNames);
roles = {'top_outer', 'top_inner', 'bottom_inner', 'bottom_outer'};

for i = 1:n
    tx = double(err_tbl.tx_rx_id(i));
    mask = double(tracks.tx_rx_id) == tx ...
        & double(tracks.(frame_col)) == double(mid_frame);
    rows = tracks(mask, :);
    if isempty(rows)
        continue;
    end
    p2p(i) = local_mean_walls(rows, roles, 'p2p', vars);
    prominence(i) = local_mean_walls(rows, roles, 'prominence', vars);
    gate_snr(i) = local_mean_walls(rows, roles, 'gate_snr', vars);
end

err_tbl.p2p = p2p;
err_tbl.prominence = prominence;
err_tbl.gate_snr = gate_snr;
end


function name = local_frame_column(tracks)
vars = tracks.Properties.VariableNames;
if ismember('frame', vars)
    name = 'frame';
elseif ismember('frame_index', vars)
    name = 'frame_index';
else
    error('axsimple_attach_quality:noFrame', 'tracks missing frame / frame_index');
end
end


function m = local_mean_walls(rows, roles, metric, vars)
vals = nan(1, numel(roles));
for k = 1:numel(roles)
    col = string(roles{k}) + "_" + string(metric);
    if ~ismember(col, vars)
        continue;
    end
    vals(k) = local_num(rows.(char(col))(1));
end
if all(~isfinite(vals))
    m = NaN;
else
    m = mean(vals, 'omitnan');
end
end


function y = local_num(x)
if iscell(x)
    x = x{1};
end
if ~isempty(x) && isnumeric(x) && isfinite(x)
    y = double(x);
else
    y = NaN;
end
end
