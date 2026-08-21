function info = wulpus_show_amode(ax, trial_folder, opts)
%WULPUS_SHOW_AMODE A-scan (raw, bandpassed, envelope) on axes vs depth (mm).
%
%   info = wulpus_show_amode(ax, trial_folder)
%   info = wulpus_show_amode(ax, trial_folder, opts)
%
%   opts (optional):
%     show_legend - display legend on ax (default true)

arguments
    ax (1, 1) matlab.graphics.axis.Axes
    trial_folder (1, :) char
    opts.acq_row (1, 1) double = 101
    opts.fs (1, 1) double = 8e6
    opts.c (1, 1) double = 1170
    opts.f_pass (1, 2) double = [0.4e6, 3.6e6]
    opts.n_samples (1, 1) double = 400
    opts.filter_order (1, 1) double = 2
    opts.show_legend (1, 1) logical = true
end

zip_files = get_all_zips_from_folder(trial_folder);
if isempty(zip_files)
    error('No ZIP files in: %s', trial_folder);
end

mid_idx = ceil(numel(zip_files) / 2);
zip_path = zip_files{mid_idx};

[df, ~] = zip_to_dataframe(zip_path);
use_row = min(opts.acq_row, height(df));

raw_sig = double(df.measurement{use_row});
raw_sig = raw_sig(1:min(opts.n_samples, numel(raw_sig)));
if numel(raw_sig) < opts.n_samples
    raw_sig(opts.n_samples) = 0;
end

[b, a] = butter(opts.filter_order, opts.f_pass / (opts.fs / 2), 'bandpass');
filtered_sig = filtfilt(b, a, raw_sig);
env_sig = abs(hilbert(filtered_sig));

time_axis = (0:opts.n_samples - 1) / opts.fs;
depth_mm = (time_axis * opts.c / 2) * 1e3;

[t_idx, r_idx] = wulpus_get_tx_rx_index(df.tx(use_row), df.rx(use_row));

axes(ax); %#ok<LAXES>
plot(ax, depth_mm, raw_sig, 'Color', [0.45 0.45 0.85], 'LineWidth', 0.8);
hold(ax, 'on');
plot(ax, depth_mm, filtered_sig, 'Color', [0.55 0.55 0.55], 'LineWidth', 0.9);
plot(ax, depth_mm, env_sig, 'Color', [0.85 0.25 0.15], 'LineWidth', 1.2);
hold(ax, 'off');
grid(ax, 'on');
xlabel(ax, 'Depth [mm]');
ylabel(ax, 'Amplitude');
if opts.show_legend
    legend(ax, 'Raw RF', 'Bandpassed', 'Envelope |hilbert|', 'Location', 'northeast');
end

[~, trial_name, ~] = fileparts(trial_folder);
title(ax, sprintf('A-mode — %s (zip %d/%d, row %d, tx=%d rx=%d)', ...
    trial_name, mid_idx, numel(zip_files), use_row, t_idx - 1, r_idx - 1));

info = struct();
info.zip_path = zip_path;
info.mid_idx = mid_idx;
info.n_zips = numel(zip_files);
info.use_row = use_row;
info.t_idx = t_idx;
info.r_idx = r_idx;
info.aq_number = df.aq_number(use_row);
info.trial_folder = trial_folder;
end
