function amp_tbl = chloc_extract_amp(data_path, depth_tbl, gates, frame_index)
%CHLOC_EXTRACT_AMP Envelope amplitude at each channel's gated top-outer sample.
%
%   amp_tbl = chloc_extract_amp(data_path, depth_tbl, gates, frame_index)
%
%   Supporting evidence only (hardware gain confounds raw amplitude).
%   If the recording ZIP / data.parquet cannot be loaded, all amp values
%   are NaN and a warning is issued.

if nargin < 4
    error('chloc_extract_amp:missingArgs', ...
        'data_path, depth_tbl, gates, and frame_index are required');
end

n = height(depth_tbl);
tx_rx_id = double(depth_tbl.tx_rx_id);
amp = nan(n, 1);
amp_tbl = table(tx_rx_id, amp);

rf_path = local_resolve_rf(data_path, gates);
if isempty(rf_path)
    warning('chloc_extract_amp:noRf', ...
        'No recording ZIP or data.parquet near %s; skipping amplitude.', ...
        char(string(data_path)));
    return;
end

try
    load_opts = local_load_opts(gates);
    [df, ~, meta] = wulpus_load_zip(rf_path, ...
        'c', load_opts.c, ...
        'f_pass', load_opts.f_pass, ...
        'filter_order', load_opts.filter_order, ...
        'fs', load_opts.fs, ...
        'n_samples', load_opts.n_samples);
catch ME
    warning('chloc_extract_amp:loadFailed', ...
        'Could not load RF from %s (%s); skipping amplitude.', ...
        rf_path, ME.message);
    return;
end

frame_index = double(frame_index);
if ~isfinite(frame_index) || frame_index < 0
    warning('chloc_extract_amp:badFrame', ...
        'frame_index=%g is not usable; skipping amplitude.', frame_index);
    return;
end

for i = 1:n
    tx = tx_rx_id(i);
    samp = local_sample(depth_tbl, i);
    if ~isfinite(samp)
        continue;
    end
    raw = local_channel_frame(df, tx, frame_index);
    if isempty(raw)
        continue;
    end
    try
        [~, ~, envelope] = wulpus_process_amode(raw, meta);
    catch
        continue;
    end
    amp(i) = local_env_at_sample(envelope, samp);
end

amp_tbl.amp = amp;
end


function rf_path = local_resolve_rf(data_path, gates)
rf_path = '';
p = char(string(data_path));
if isempty(p)
    return;
end
if isfile(p) && endsWith(lower(p), '.zip')
    rf_path = p;
    return;
end
if isfile(p) && endsWith(lower(p), '.parquet')
    rf_path = p;
    return;
end

folder = p;
if isfile(p)
    folder = fileparts(p);
end
if ~isfolder(folder)
    return;
end

if isfile(fullfile(folder, 'data.parquet'))
    rf_path = folder;
    return;
end

if isstruct(gates) && isfield(gates, 'recording') && ~isempty(gates.recording)
    cand = fullfile(folder, char(string(gates.recording)));
    if isfile(cand)
        rf_path = cand;
        return;
    end
end

hits = dir(fullfile(folder, '*.zip'));
if ~isempty(hits)
    rf_path = fullfile(hits(1).folder, hits(1).name);
end
end


function opts = local_load_opts(gates)
opts = struct();
opts.c = 1170;
opts.fs = NaN;
opts.n_samples = NaN;
opts.filter_order = 2;
opts.f_pass = [0.4e6, 3.6e6];
if ~isstruct(gates)
    return;
end
if isfield(gates, 'sound_speed_mps') && ~isempty(gates.sound_speed_mps)
    v = double(gates.sound_speed_mps);
    if isfinite(v) && v > 0
        opts.c = v;
    end
end
if isfield(gates, 'sampling_freq_hz') && ~isempty(gates.sampling_freq_hz)
    v = double(gates.sampling_freq_hz);
    if isfinite(v) && v > 0
        opts.fs = v;
    end
end
lo = NaN;
hi = NaN;
if isfield(gates, 'low_cut_hz') && ~isempty(gates.low_cut_hz)
    lo = double(gates.low_cut_hz);
end
if isfield(gates, 'high_cut_hz') && ~isempty(gates.high_cut_hz)
    hi = double(gates.high_cut_hz);
end
if isfinite(lo) && isfinite(hi) && lo > 0 && hi > lo
    opts.f_pass = [lo, hi];
end
end


function raw = local_channel_frame(df, tx, frame_index)
raw = [];
if ~istable(df) || ~ismember('tx_rx_id', df.Properties.VariableNames) ...
        || ~ismember('measurement', df.Properties.VariableNames)
    return;
end
mask = double(df.tx_rx_id) == double(tx);
rows = find(mask);
if isempty(rows)
    return;
end
idx = frame_index + 1;  % tracks frame is 0-based into this channel's rows
if idx < 1 || idx > numel(rows)
    return;
end
raw = df.measurement{rows(idx)};
end


function samp = local_sample(depth_tbl, i)
samp = NaN;
if ismember('sample', depth_tbl.Properties.VariableNames)
    samp = local_num(depth_tbl.sample(i));
end
end


function amp = local_env_at_sample(envelope, sample)
amp = NaN;
envelope = double(envelope(:));
if isempty(envelope) || ~isfinite(sample)
    return;
end
idx = sample + 1;  % 0-based sample -> MATLAB index
n = numel(envelope);
if idx < 1 || idx > n
    return;
end
if abs(idx - round(idx)) < 1e-9
    amp = envelope(round(idx));
else
    amp = interp1((1:n)', envelope, idx, 'linear', NaN);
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
