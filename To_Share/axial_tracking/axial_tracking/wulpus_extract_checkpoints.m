function extracted = wulpus_extract_checkpoints(tracks, checkpoints)
%WULPUS_EXTRACT_CHECKPOINTS Pull OD/ID/thickness at start/mid/end per channel.
%
%   extracted = wulpus_extract_checkpoints(tracks, checkpoints)
%
%   tracks       - table from wulpus_load_gates (parquet)
%   checkpoints  - struct from wulpus_load_checkpoints
%
%   Returns a table with columns:
%     tx_rx_id, checkpoint, frame,
%     overall_diameter_mm, internal_diameter_mm,
%     top_thickness_mm, bottom_thickness_mm

if nargin < 2
    error('wulpus_extract_checkpoints:missingArgs', ...
        'tracks and checkpoints are required');
end
if ~istable(tracks)
    error('wulpus_extract_checkpoints:badTracks', 'tracks must be a table');
end

frame_col = local_frame_column(tracks);
if ~ismember('tx_rx_id', tracks.Properties.VariableNames)
    error('wulpus_extract_checkpoints:noTxRx', 'tracks missing tx_rx_id column');
end

metric_cols = { ...
    'overall_diameter_mm', 'internal_diameter_mm', ...
    'top_thickness_mm', 'bottom_thickness_mm'};
for i = 1:numel(metric_cols)
    if ~ismember(metric_cols{i}, tracks.Properties.VariableNames)
        error('wulpus_extract_checkpoints:missingMetric', ...
            'tracks missing column: %s', metric_cols{i});
    end
end

tx_ids = unique(tracks.tx_rx_id, 'stable');
tx_ids = tx_ids(:)';
cp_names = {'start', 'mid', 'end'};
cp_frames = [checkpoints.start_frame, checkpoints.mid_frame, checkpoints.end_frame];

n = numel(tx_ids) * numel(cp_names);
tx_rx_id = zeros(n, 1);
checkpoint = strings(n, 1);
frame = zeros(n, 1);
overall_diameter_mm = nan(n, 1);
internal_diameter_mm = nan(n, 1);
top_thickness_mm = nan(n, 1);
bottom_thickness_mm = nan(n, 1);

row = 0;
for i = 1:numel(tx_ids)
    tid = tx_ids(i);
    ch_mask = tracks.tx_rx_id == tid;
    ch_frames = tracks.(frame_col)(ch_mask);
    for j = 1:numel(cp_names)
        row = row + 1;
        f = cp_frames(j);
        tx_rx_id(row) = tid;
        checkpoint(row) = cp_names{j};
        frame(row) = f;

        hit = find(ch_frames == f, 1, 'first');
        if isempty(hit)
            continue;
        end
        idx = find(ch_mask);
        idx = idx(hit);
        overall_diameter_mm(row) = local_num(tracks.overall_diameter_mm(idx));
        internal_diameter_mm(row) = local_num(tracks.internal_diameter_mm(idx));
        top_thickness_mm(row) = local_num(tracks.top_thickness_mm(idx));
        bottom_thickness_mm(row) = local_num(tracks.bottom_thickness_mm(idx));
    end
end

extracted = table( ...
    tx_rx_id, checkpoint, frame, ...
    overall_diameter_mm, internal_diameter_mm, ...
    top_thickness_mm, bottom_thickness_mm);
end


function name = local_frame_column(tracks)
vars = tracks.Properties.VariableNames;
if ismember('frame', vars)
    name = 'frame';
elseif ismember('frame_index', vars)
    name = 'frame_index';
else
    error('wulpus_extract_checkpoints:noFrame', ...
        'tracks missing frame / frame_index column');
end
end


function v = local_num(x)
if iscell(x)
    x = x{1};
end
if isempty(x) || (isnumeric(x) && ~isfinite(x))
    v = NaN;
else
    v = double(x);
end
end
