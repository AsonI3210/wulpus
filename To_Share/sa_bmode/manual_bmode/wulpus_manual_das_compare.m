function wulpus_manual_das_compare(trial_folder_names, opts)
%WULPUS_MANUAL_DAS_COMPARE Manual spherical DAS B-mode (+ A-mode) for N trials.
%
%   wulpus_manual_das_compare(trial_folder_names)
%   wulpus_manual_das_compare(trial_folder_names, opts)
%
%   trial_folder_names - cell of folder names under matlab_bmode/
%   opts.pitch - element pitch [m] (default 905.7e-6)
%   opts.c - sound speed [m/s] for depth conversion and beamforming (default 1170)
%   opts.lateral_fov_scale - optional; widens lateral imaging grid (default 1.0)
%   opts.active_element_indices - optional MATLAB indices 1-8 for SA TX/RX (default all)
%   opts.beamformer - 'envelope' (default), 'coherent', 'both', or 'mv-capon'
%   opts.mv_diagonal_loading - optional MV diagonal loading fraction (default 0.05)
%   opts.mv_covariance_window_samples - optional odd MV window length (0 = auto)
%   opts.pulse_echo_stack_mode - 'all_tx_per_rx' (default) or 'diagonal'
%   opts.show_tx_rx_coverage - plot TX-RX coverage figure (default true)
%   opts.show_bmode - plot B-mode row(s); runs beamforming when true (default true)
%   opts.show_amode - plot A-mode row (default true)
%   opts.show_pulse_echo - plot pulse-echo stack row (default true)
%   opts.data_dir - optional matlab_bmode/ root for trial folders
%   opts.apodization_enabled - enable RX F-number apodization (default true)
%   opts.use_hanning - Hanning taper within aperture when apodization on (default true)
%   opts.bmode_equal_mm_scale - true for 1:1 mm B-mode aspect ratio (default false)
%   opts.bmode_depth_trim_mm - exclude depths below this from B-mode display and
%     normalization reference in mm (0 = full depth, default)
%   Loads ZIP logs, beamforms without USTB, plots TX-RX, B-mode, A-mode,
%   and pulse-echo channel stack.

if nargin < 1
    trial_folder_names = {'Trial1', 'Trial2'};
end

if nargin < 2 || isempty(opts)
    opts = struct();
end

if isempty(trial_folder_names)
    error('wulpus_manual_das_compare:emptyList', ...
        'trial_folder_names must contain at least one folder name.');
end

PITCH_M = get_numeric_opt(opts, 'pitch', 905.7e-6);
C_M = get_numeric_opt(opts, 'c', 1170);
if isfield(opts, 'lateral_fov_scale') && ~isempty(opts.lateral_fov_scale)
    LATERAL_FOV_SCALE = opts.lateral_fov_scale;
else
    LATERAL_FOV_SCALE = 1.0;
end

if isfield(opts, 'active_element_indices') && ~isempty(opts.active_element_indices)
    ACTIVE_ELEMENT_INDICES = opts.active_element_indices(:)';
else
    ACTIVE_ELEMENT_INDICES = [];
end

if isfield(opts, 'pulse_echo_stack_mode') && ~isempty(opts.pulse_echo_stack_mode)
    PULSE_ECHO_STACK_MODE = lower(string(opts.pulse_echo_stack_mode));
else
    PULSE_ECHO_STACK_MODE = "all_tx_per_rx";
end
valid_pulse_echo_modes = ["diagonal", "all_tx_per_rx"];
if ~any(PULSE_ECHO_STACK_MODE == valid_pulse_echo_modes)
    error('wulpus_manual_das_compare:invalidPulseEchoMode', ...
        'opts.pulse_echo_stack_mode must be ''diagonal'' or ''all_tx_per_rx''.');
end

if isfield(opts, 'beamformer') && ~isempty(opts.beamformer)
    BEAMFORMER = lower(string(opts.beamformer));
else
    BEAMFORMER = "envelope";
end
valid_beamformers = ["envelope", "coherent", "both", "mv-capon"];
if ~any(BEAMFORMER == valid_beamformers)
    error('wulpus_manual_das_compare:invalidBeamformer', ...
        'opts.beamformer must be ''envelope'', ''coherent'', ''both'', or ''mv-capon''.');
end
compare_both = (BEAMFORMER == "both");
use_mv_capon = (BEAMFORMER == "mv-capon");

SHOW_TX_RX_COVERAGE = get_logical_opt(opts, 'show_tx_rx_coverage', true);
SHOW_BMODE = get_logical_opt(opts, 'show_bmode', true);
SHOW_AMODE = get_logical_opt(opts, 'show_amode', true);
SHOW_PULSE_ECHO = get_logical_opt(opts, 'show_pulse_echo', true);
if ~SHOW_TX_RX_COVERAGE && ~SHOW_BMODE && ~SHOW_AMODE && ~SHOW_PULSE_ECHO
    error('wulpus_manual_das_compare:noPlots', ...
        'At least one of show_tx_rx_coverage, show_bmode, show_amode, or show_pulse_echo must be true.');
end

APODIZATION_ENABLED = get_logical_opt(opts, 'apodization_enabled', true);
USE_HANNING = get_logical_opt(opts, 'use_hanning', true);
BMODE_EQUAL_MM_SCALE = get_logical_opt(opts, 'bmode_equal_mm_scale', false);
BMODE_DEPTH_TRIM_MM = get_numeric_opt(opts, 'bmode_depth_trim_mm', 0);
if APODIZATION_ENABLED && USE_HANNING
    apod_window = 'hanning';
else
    apod_window = 'none';
end

[x_el_all, ~, ~, ~] = wulpus_element_positions(8, PITCH_M);
if isempty(ACTIVE_ELEMENT_INDICES)
    active_idx = (1:8)';
else
    active_idx = unique(round(ACTIVE_ELEMENT_INDICES(:)), 'stable');
    if any(active_idx < 1) || any(active_idx > 8) || any(active_idx ~= floor(active_idx))
        error('wulpus_manual_das_compare:invalidActiveSet', ...
            'active_element_indices must be integers in [1, 8].');
    end
    active_idx = sort(active_idx);
end
physical_half_width_m = max(abs(x_el_all(active_idx)));
n_active = numel(active_idx);

clc; close all;

nTrials = numel(trial_folder_names);
if isfield(opts, 'data_dir') && ~isempty(opts.data_dir)
    paths = wulpus_manual_paths(trial_folder_names, opts.data_dir);
else
    paths = wulpus_manual_paths(trial_folder_names);
end

fprintf('=== WULPUS manual DAS compare ===\n');
fprintf('Package: %s\n', paths.pkg_dir);
fprintf('Data:    %s\n', paths.data_dir);
fprintf('Trials:  %s\n', strjoin(trial_folder_names, ', '));
fprintf('Beamformer: %s\n', BEAMFORMER);
fprintf('Sound speed: %.0f m/s\n', C_M);
fprintf('Active elements: %d/%d (MATLAB idx %s, hw ch %s)\n\n', ...
    n_active, 8, mat2str(active_idx'), mat2str(active_idx' - 1));

rf = cell(1, nTrials);
exp = cell(1, nTrials);
meta = cell(1, nTrials);
bmode_envelope = cell(1, nTrials);
bmode_coherent = cell(1, nTrials);
bmode_mv = cell(1, nTrials);

%% Load trials
for k = 1:nTrials
    [rf{k}, exp{k}, meta{k}] = wulpus_load_trial(paths.trial_dirs{k}, 'c', C_M);
    if k < nTrials
        fprintf('\n');
    end
end

figW = min(400 * nTrials + 100, 1600);

%% TX-RX coverage maps
if SHOW_TX_RX_COVERAGE
    figure('Color', 'w', 'Name', 'TX-RX coverage', 'Position', [80 80 figW 420]);
    for k = 1:nTrials
        subplot(1, nTrials, k);
        imagesc(meta{k}.filled_pairs);
        axis xy; colorbar;
        title(sprintf('%s (%d pairs)', trial_folder_names{k}, meta{k}.n_filled_pairs));
        xlabel('TX index'); ylabel('RX index');
    end
end

x_axis = [];
z_axis = [];
if SHOW_BMODE
    %% Beamform (F-number 1.7 - same as USTB_sidebyside when apodization enabled)
    f_number = 1.7;
    grid_args = {
        'pitch', PITCH_M, ...
        'lateral_fov_scale', LATERAL_FOV_SCALE, ...
        'apodization_enabled', APODIZATION_ENABLED, ...
        'apodization_window', apod_window, ...
        'f_number', f_number, ...
        'active_element_indices', active_idx'};

    if isfield(opts, 'mv_diagonal_loading') && ~isempty(opts.mv_diagonal_loading)
        grid_args = [grid_args, {'mv_diagonal_loading', opts.mv_diagonal_loading}];
    end
    if isfield(opts, 'mv_covariance_window_samples') && ~isempty(opts.mv_covariance_window_samples)
        grid_args = [grid_args, {'mv_covariance_window_samples', opts.mv_covariance_window_samples}];
    end

    if ~APODIZATION_ENABLED
        fprintf('\nApodization: off\n');
    else
        fprintf('\nApodization: F=%.1f, window=%s (RX only, min aperture ~1.5 pitch)\n', ...
            f_number, apod_window);
    end
    fprintf('Geometry: 1x8 collinear, pitch=%.0f um, FOV scale=%.2fx, active lateral FOV ~%.2f mm\n', ...
        PITCH_M * 1e6, LATERAL_FOV_SCALE, 2 * physical_half_width_m * 1e3 * LATERAL_FOV_SCALE);

    for k = 1:nTrials
        if BEAMFORMER == "envelope" || compare_both
            fprintf('\nBeamforming %s (envelope DAS)...\n', trial_folder_names{k});
            tic;
            [bmode_envelope{k}, xk, zk] = manual_das_sa(rf{k}, meta{k}, grid_args{:});
            fprintf('  Done in %.1f s\n', toc);
            if k == 1
                x_axis = xk;
                z_axis = zk;
            end
        end

        if BEAMFORMER == "coherent" || compare_both
            fprintf('\nBeamforming %s (coherent RF DAS)...\n', trial_folder_names{k});
            tic;
            [bmode_coherent{k}, xk, zk] = manual_das_sa_coherent(rf{k}, meta{k}, grid_args{:});
            fprintf('  Done in %.1f s\n', toc);
            if k == 1 && isempty(x_axis)
                x_axis = xk;
                z_axis = zk;
            end
        end

        if use_mv_capon
            fprintf('\nBeamforming %s (MV Capon)...\n', trial_folder_names{k});
            tic;
            [bmode_mv{k}, xk, zk] = manual_mv_capon_sa(rf{k}, meta{k}, grid_args{:});
            fprintf('  Done in %.1f s\n', toc);
            if k == 1 && isempty(x_axis)
                x_axis = xk;
                z_axis = zk;
            end
        end
    end
end

%% B-mode, A-mode, and pulse-echo compare
n_bmode_rows = SHOW_BMODE * (1 + compare_both + use_mv_capon);
n_plot_rows = n_bmode_rows + SHOW_AMODE + SHOW_PULSE_ECHO;
if n_plot_rows > 0
    fig_h = 350 * n_plot_rows + 100;
    figure('Color', 'w', 'Name', 'B-mode, A-mode, and pulse-echo compare', ...
        'Position', [80 80 figW fig_h]);

    for k = 1:nTrials
        plot_row = 1;

        if SHOW_BMODE && (BEAMFORMER == "envelope" || compare_both)
            axB = subplot(n_plot_rows, nTrials, (plot_row - 1) * nTrials + k);
            title_suffix = 'envelope DAS';
            if ~compare_both
                title_suffix = sprintf('%d/%d elements, %d TX-RX pairs', ...
                    n_active, 8, meta{k}.n_filled_pairs);
            end
            wulpus_show_bmode(axB, bmode_envelope{k}, x_axis, z_axis, ...
                sprintf('%s — %s', trial_folder_names{k}, title_suffix), 40, ...
                'physical_half_width_m', physical_half_width_m, ...
                'equal_mm_scale', BMODE_EQUAL_MM_SCALE, ...
                'depth_trim_mm', BMODE_DEPTH_TRIM_MM);
            plot_row = plot_row + 1;
        end

        if SHOW_BMODE && (BEAMFORMER == "coherent" || compare_both)
            axB = subplot(n_plot_rows, nTrials, (plot_row - 1) * nTrials + k);
            wulpus_show_bmode(axB, bmode_coherent{k}, x_axis, z_axis, ...
                sprintf('%s — coherent RF DAS', trial_folder_names{k}), 40, ...
                'physical_half_width_m', physical_half_width_m, ...
                'equal_mm_scale', BMODE_EQUAL_MM_SCALE, ...
                'depth_trim_mm', BMODE_DEPTH_TRIM_MM);
            plot_row = plot_row + 1;
        end

        if SHOW_BMODE && use_mv_capon
            axB = subplot(n_plot_rows, nTrials, (plot_row - 1) * nTrials + k);
            title_suffix = sprintf('%d/%d elements, %d TX-RX pairs', ...
                n_active, 8, meta{k}.n_filled_pairs);
            wulpus_show_bmode(axB, bmode_mv{k}, x_axis, z_axis, ...
                sprintf('%s — MV Capon (%s)', trial_folder_names{k}, title_suffix), 40, ...
                'physical_half_width_m', physical_half_width_m, ...
                'equal_mm_scale', BMODE_EQUAL_MM_SCALE, ...
                'depth_trim_mm', BMODE_DEPTH_TRIM_MM);
            plot_row = plot_row + 1;
        end

        if SHOW_AMODE
            axA = subplot(n_plot_rows, nTrials, (plot_row - 1) * nTrials + k);
            wulpus_show_amode(axA, paths.trial_dirs{k}, 'show_legend', k == 1, 'c', C_M);
            plot_row = plot_row + 1;
        end

        if SHOW_PULSE_ECHO
            axS = subplot(n_plot_rows, nTrials, (plot_row - 1) * nTrials + k);
            if PULSE_ECHO_STACK_MODE == "all_tx_per_rx"
                pe_title_suffix = 'pulse-echo (all TX-RX)';
            else
                pe_title_suffix = 'pulse-echo (TX=RX)';
            end
            info = wulpus_show_pulse_echo_stack(axS, rf{k}, meta{k}, ...
                sprintf('%s — %s', trial_folder_names{k}, pe_title_suffix), 40, ...
                'physical_half_width_m', physical_half_width_m, ...
                'pitch', PITCH_M, ...
                'active_element_indices', active_idx', ...
                'pair_mode', char(PULSE_ECHO_STACK_MODE));
            if PULSE_ECHO_STACK_MODE == "all_tx_per_rx"
                fprintf('\n--- RX-group TX peaks: %s ---\n', trial_folder_names{k});
                wulpus_print_rx_group_tx_peaks(info, rf{k});
            end
        end
    end
end

%% Summary
fprintf('\nSummary:\n');
for k = 1:nTrials
    fprintf('  %s: %d zips, %d filled pairs\n', ...
        trial_folder_names{k}, meta{k}.n_zips, meta{k}.n_filled_pairs);
    disp(exp{k}(:, {'tx_idx', 'rx_idx', 'aq_number', 'zip_file'}));
end
end

function value = get_logical_opt(opts, field_name, default_value)
if isfield(opts, field_name)
    value = logical(opts.(field_name));
else
    value = default_value;
end
end

function value = get_numeric_opt(opts, field_name, default_value)
if isfield(opts, field_name) && ~isempty(opts.(field_name))
    value = opts.(field_name);
else
    value = default_value;
end
end
