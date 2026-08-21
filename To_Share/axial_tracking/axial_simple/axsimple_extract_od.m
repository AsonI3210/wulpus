function [coverage, od] = axsimple_extract_od(tracks, checkpoints)
%AXSIMPLE_EXTRACT_OD Pull overall diameter at start/mid/end for every channel.
%
%   Channels with missing / non-finite OD are kept in coverage and left as
%   NaN in od. Nothing is assumed about which RX indices are present.

if nargin < 2
    error('axsimple_extract_od:missingArgs', 'tracks and checkpoints are required');
end
if ~istable(tracks)
    error('axsimple_extract_od:badTracks', 'tracks must be a table');
end
if ~ismember('tx_rx_id', tracks.Properties.VariableNames)
    error('axsimple_extract_od:noTxRx', 'tracks missing tx_rx_id');
end
if ~ismember('overall_diameter_mm', tracks.Properties.VariableNames)
    error('axsimple_extract_od:noOD', 'tracks missing overall_diameter_mm');
end

frame_col = local_frame_column(tracks);
tx_ids = unique(double(tracks.tx_rx_id), 'stable');
tx_ids = tx_ids(:);

n = numel(tx_ids);
tx_rx_id = tx_ids;
od_start = nan(n, 1);
od_mid = nan(n, 1);
od_end = nan(n, 1);
has_start = false(n, 1);
has_mid = false(n, 1);
has_end = false(n, 1);

for i = 1:n
    mask = double(tracks.tx_rx_id) == tx_ids(i);
    ch_frames = double(tracks.(frame_col)(mask));
    ch_od = local_col_num(tracks.overall_diameter_mm(mask));

    od_start(i) = local_at_frame(ch_frames, ch_od, checkpoints.start_frame);
    od_mid(i) = local_at_frame(ch_frames, ch_od, checkpoints.mid_frame);
    od_end(i) = local_at_frame(ch_frames, ch_od, checkpoints.end_frame);
    has_start(i) = isfinite(od_start(i));
    has_mid(i) = isfinite(od_mid(i));
    has_end(i) = isfinite(od_end(i));
end

scored = has_start & has_mid;
us_delta = od_mid - od_start;

coverage = table(tx_rx_id, has_start, has_mid, has_end, scored, ...
    'VariableNames', {'tx_rx_id', 'has_start', 'has_mid', 'has_end', 'scored'});
od = table(tx_rx_id, od_start, od_mid, od_end, us_delta, scored, ...
    'VariableNames', {'tx_rx_id', 'od_start', 'od_mid', 'od_end', 'us_delta', 'scored'});
end


function name = local_frame_column(tracks)
vars = tracks.Properties.VariableNames;
if ismember('frame', vars)
    name = 'frame';
elseif ismember('frame_index', vars)
    name = 'frame_index';
else
    error('axsimple_extract_od:noFrame', 'tracks missing frame / frame_index');
end
end


function v = local_at_frame(frames, vals, f)
hit = find(frames == double(f), 1, 'first');
if isempty(hit)
    v = NaN;
else
    v = vals(hit);
end
end


function y = local_col_num(x)
y = nan(numel(x), 1);
for i = 1:numel(x)
    xi = x(i);
    if iscell(xi)
        xi = xi{1};
    end
    if ~isempty(xi) && isnumeric(xi) && isfinite(xi)
        y(i) = double(xi);
    end
end
end
