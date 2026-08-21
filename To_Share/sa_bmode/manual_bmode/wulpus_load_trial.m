function [rf_matrix, experiment_table, meta] = wulpus_load_trial(trial_folder, opts)
%WULPUS_LOAD_TRIAL Load all ZIP logs in a folder into [samples x rx x tx].
%
%   [rf_matrix, experiment_table, meta] = wulpus_load_trial(trial_folder)
%   [rf_matrix, experiment_table, meta] = wulpus_load_trial(trial_folder, opts)
%
%   opts fields (all optional):
%     acq_row      - acquisition row per zip (default 101)
%     n_samples    - samples to keep (default 400)
%     n_elements   - array size (default 8)
%     fs           - sampling rate Hz (default 8e6)
%     c            - sound speed m/s (default 1170)
%     f_pass       - bandpass [low high] Hz (default [0.4e6 3.6e6])
%     filter_order - Butterworth order (default 2)

arguments
    trial_folder (1, :) char
    opts.acq_row (1, 1) double = 101
    opts.n_samples (1, 1) double = 400
    opts.n_elements (1, 1) double = 8
    opts.fs (1, 1) double = 8e6
    opts.c (1, 1) double = 1170
    opts.f_pass (1, 2) double = [0.4e6, 3.6e6]
    opts.filter_order (1, 1) double = 2
end

if ~isfolder(trial_folder)
    error('Trial folder not found: %s', trial_folder);
end

zip_files = get_all_zips_from_folder(trial_folder);
n_zips = numel(zip_files);
n_elements = opts.n_elements;
n_samples = opts.n_samples;

[b, a] = butter(opts.filter_order, opts.f_pass / (opts.fs / 2), 'bandpass');

experiment_table = table();
rf_matrix = zeros(n_samples, n_elements, n_elements);

fprintf('Loading %d ZIP file(s) from %s\n', n_zips, trial_folder);

for i = 1:n_zips
    [temp_df, ~] = zip_to_dataframe(zip_files{i});
    n_rows = height(temp_df);
    use_row = min(opts.acq_row, n_rows);

    raw_sig = double(temp_df.measurement{use_row});
    if numel(raw_sig) < n_samples
        warning('wulpus_load_trial:shortTrace', ...
            '%s row %d has %d samples (expected %d). Zero-padding.', ...
            zip_files{i}, use_row, numel(raw_sig), n_samples);
        raw_sig(n_samples) = 0;
    end
    raw_sig = raw_sig(1:n_samples);
    filtered_sig = filtfilt(b, a, raw_sig);

    tx_raw = temp_df.tx(use_row);
    rx_raw = temp_df.rx(use_row);
    [t, r] = wulpus_get_tx_rx_index(tx_raw, rx_raw);

    new_row = table();
    new_row.zip_file = string(zip_files{i});
    new_row.row_idx = use_row;
    new_row.tx = tx_raw;
    new_row.rx = rx_raw;
    new_row.tx_idx = t;
    new_row.rx_idx = r;
    new_row.aq_number = temp_df.aq_number(use_row);
    experiment_table = [experiment_table; new_row]; %#ok<AGROW>

    if t <= n_elements && r <= n_elements
        if any(rf_matrix(:, r, t))
            warning('wulpus_load_trial:overwrite', ...
                'Overwriting rf_matrix(:, %d, %d) from %s', r, t, zip_files{i});
        end
        rf_matrix(:, r, t) = filtered_sig;
    else
        warning('wulpus_load_trial:outOfRange', ...
            'tx/rx (%d,%d) out of range for %s', t, r, zip_files{i});
    end
end

filled = squeeze(any(rf_matrix, 1));
meta = struct();
meta.fs = opts.fs;
meta.c = opts.c;
meta.n_samples = n_samples;
meta.n_elements = n_elements;
meta.n_zips = n_zips;
meta.filled_pairs = filled;
meta.n_filled_pairs = nnz(filled);
meta.t0 = 0;

fprintf('  Non-empty TX-RX pairs: %d\n', meta.n_filled_pairs);
end
