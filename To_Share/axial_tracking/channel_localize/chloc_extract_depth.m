function depth_tbl = chloc_extract_depth(tracks, checkpoints, gates)
%CHLOC_EXTRACT_DEPTH Tracked top-outer sample and depth at start/mid/end.
%
%   depth_tbl = chloc_extract_depth(tracks, checkpoints, gates)
%
%   Uses tracks.top_outer_sample at checkpoint frames. Does not use gate
%   seed windows. Depth:
%     depth_mm = (sample / fs) * (c / 2) * 1000
%   fs and c come from the gate JSON when present.

if nargin < 2
    error('chloc_extract_depth:missingArgs', 'tracks and checkpoints are required');
end
if nargin < 3
    gates = struct();
end
if ~istable(tracks)
    error('chloc_extract_depth:badTracks', 'tracks must be a table');
end
if ~ismember('tx_rx_id', tracks.Properties.VariableNames)
    error('chloc_extract_depth:noTxRx', 'tracks missing tx_rx_id');
end
if ~ismember('top_outer_sample', tracks.Properties.VariableNames)
    error('chloc_extract_depth:noSample', ...
        'tracks missing top_outer_sample (re-save gates/tracks in the viewer)');
end

[fs, c] = local_fs_c(gates);
frame_col = local_frame_column(tracks);
tx_ids = unique(double(tracks.tx_rx_id), 'stable');
tx_ids = tx_ids(:);
n = numel(tx_ids);

tx_rx_id = tx_ids;
physical_slot = wulpus_physical_slot(tx_ids);
sample_start = nan(n, 1);
sample_mid = nan(n, 1);
sample_end = nan(n, 1);

for i = 1:n
    mask = double(tracks.tx_rx_id) == tx_ids(i);
    ch_frames = double(tracks.(frame_col)(mask));
    ch_samp = local_col_num(tracks.top_outer_sample(mask));
    sample_start(i) = local_at_frame(ch_frames, ch_samp, checkpoints.start_frame);
    sample_mid(i) = local_at_frame(ch_frames, ch_samp, checkpoints.mid_frame);
    sample_end(i) = local_at_frame(ch_frames, ch_samp, checkpoints.end_frame);
end

depth_start_mm = local_sample_to_depth(sample_start, fs, c);
depth_mid_mm = local_sample_to_depth(sample_mid, fs, c);
depth_end_mm = local_sample_to_depth(sample_end, fs, c);

depth_tbl = table(tx_rx_id, physical_slot, ...
    sample_start, sample_mid, sample_end, ...
    depth_start_mm, depth_mid_mm, depth_end_mm);
end


function [fs, c] = local_fs_c(gates)
fs = 8e6;
c = 1170;
if ~isstruct(gates)
    return;
end
if isfield(gates, 'sampling_freq_hz') && ~isempty(gates.sampling_freq_hz)
    v = double(gates.sampling_freq_hz);
    if isfinite(v) && v > 0
        fs = v;
    end
end
if isfield(gates, 'sound_speed_mps') && ~isempty(gates.sound_speed_mps)
    v = double(gates.sound_speed_mps);
    if isfinite(v) && v > 0
        c = v;
    end
end
end


function d = local_sample_to_depth(sample, fs, c)
d = (sample / fs) * (c / 2) * 1e3;
end


function name = local_frame_column(tracks)
vars = tracks.Properties.VariableNames;
if ismember('frame', vars)
    name = 'frame';
elseif ismember('frame_index', vars)
    name = 'frame_index';
else
    error('chloc_extract_depth:noFrame', 'tracks missing frame / frame_index');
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
    y(i) = local_num(x(i));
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
