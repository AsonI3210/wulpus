function [raw, filtered, envelope, depth_mm] = wulpus_process_amode(raw_in, meta)
%WULPUS_PROCESS_AMODE Bandpass + Hilbert envelope and depth axis for one frame.
%
%   [raw, filtered, envelope, depth_mm] = wulpus_process_amode(raw_in, meta)
%
%   meta fields used: fs, c, n_samples, f_pass, filter_order

raw = double(raw_in(:));
n_samples = meta.n_samples;
raw = raw(1:min(n_samples, numel(raw)));
if numel(raw) < n_samples
    raw(n_samples) = 0;
end

[b, a] = butter(meta.filter_order, meta.f_pass / (meta.fs / 2), 'bandpass');
filtered = filtfilt(b, a, raw);
envelope = abs(hilbert(filtered));

depth_mm = ((0:n_samples - 1) / meta.fs) * (meta.c / 2) * 1e3;
depth_mm = depth_mm(:);
end
