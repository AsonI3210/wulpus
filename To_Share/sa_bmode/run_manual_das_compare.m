%% Launcher: run from sa_bmode/.
% Adds manual_bmode/ to path and runs the compare script.
%
% Folder names under sa_bmode/ (add or remove entries as needed)
trial_folder_names = {'July03-SingleWire'};
% trial_folder_names = {'Trial1', 'Trial2', 'Trial3', 'Movement1'};

% Element pitch [m] (center-to-center spacing)
PITCH_M = 905.7e-6;

% Sound speed [m/s] for depth conversion and beamforming (default 1170 = gel/phantom)
C_M = 1170;

% Lateral FOV scale: 1.0 = physical aperture; try 1.33 or 2.0 for wider FOV
LATERAL_FOV_SCALE = 1.0;

% Active elements for SA beamforming (MATLAB indices 1-8 = hardware channels 0-7)
% ACTIVE_ELEMENT_INDICES = 1:8;           % all elements
ACTIVE_ELEMENT_INDICES = [1:8]; % example: center 5 elements

% Beamformer: 'envelope' (default), 'coherent', 'both', or 'mv-capon'
% Envelope DAS is the supported path. Coherent and MV-Capon are unfinished.
BEAMFORMER = 'envelope';

% Plot visibility (all true = current behavior)
SHOW_TX_RX_COVERAGE = false;
SHOW_BMODE          = true;
SHOW_AMODE          = false;
SHOW_PULSE_ECHO     = false;

% B-mode display scaling
BMODE_EQUAL_MM_SCALE = true; % true = 1:1 mm aspect ratio (x and y)
% Near-field crosstalk exclusion (0 = full depth; try 5 for compare plots)
BMODE_DEPTH_TRIM_MM = 5;

% Apodization (RX only; F=1.7 when enabled)
APODIZATION_ENABLED = false;   % false = no F-number gate, no taper
USE_HANNING         = false;   % false = F-number gate only ('none' window)

% Resolve manual_bmode/ from the installed package (not MATLAB editor temp copies)
pkg_dir = fileparts(which('wulpus_manual_das_compare'));
if isempty(pkg_dir)
    pkg_dir = fullfile(pwd, 'manual_bmode');
end
if ~isfolder(pkg_dir)
    error('run_manual_das_compare:missingPackage', ...
        ['Could not find manual_bmode. cd to sa_bmode/ before running, ', ...
         'or save this script and ensure manual_bmode/ is on the path.']);
end
data_dir = fileparts(pkg_dir);
addpath(pkg_dir);
opts = struct( ...
    'pitch', PITCH_M, ...
    'c', C_M, ...
    'lateral_fov_scale', LATERAL_FOV_SCALE, ...
    'active_element_indices', ACTIVE_ELEMENT_INDICES, ...
    'beamformer', BEAMFORMER, ...
    'data_dir', data_dir, ...
    'show_tx_rx_coverage', SHOW_TX_RX_COVERAGE, ...
    'show_bmode', SHOW_BMODE, ...
    'show_amode', SHOW_AMODE, ...
    'show_pulse_echo', SHOW_PULSE_ECHO, ...
    'apodization_enabled', APODIZATION_ENABLED, ...
    'use_hanning', USE_HANNING, ...
    'bmode_equal_mm_scale', BMODE_EQUAL_MM_SCALE, ...
    'bmode_depth_trim_mm', BMODE_DEPTH_TRIM_MM);
wulpus_manual_das_compare(trial_folder_names, opts);

%% Pitch / sound-speed parameter sweep (self-contained — run this section alone)
RUN_SWEEP = false;   % set true to run sweep (e.g. when running this section or full script)

% Paths (required when running this section independently)
pkg_dir = fileparts(which('wulpus_manual_das_compare'));
if isempty(pkg_dir)
    pkg_dir = fullfile(pwd, 'manual_bmode');
end
if ~isfolder(pkg_dir)
    error('run_manual_das_compare:missingPackage', ...
        ['Could not find manual_bmode. cd to sa_bmode/ before running, ', ...
         'or save this script and ensure manual_bmode/ is on the path.']);
end
data_dir = fileparts(pkg_dir);
addpath(pkg_dir);

% Inherit launcher settings when present; otherwise use defaults
if ~exist('LATERAL_FOV_SCALE', 'var'), LATERAL_FOV_SCALE = 1.0; end
if ~exist('ACTIVE_ELEMENT_INDICES', 'var'), ACTIVE_ELEMENT_INDICES = 1:8; end
if ~exist('APODIZATION_ENABLED', 'var'), APODIZATION_ENABLED = false; end
if ~exist('USE_HANNING', 'var'), USE_HANNING = false; end
if ~exist('BMODE_DEPTH_TRIM_MM', 'var'), BMODE_DEPTH_TRIM_MM = 5; end

SWEEP_TRIAL_FOLDER = 'July03-SingleWire';   % single trial to optimize

% Ranges — any numeric vector works (colon, linspace, explicit list)
PITCH_M_VALUES = 900e-6:1e-6:915e-6;       % [m]
C_M_VALUES     = 1140:20:1200;              % [m/s]

SWEEP_OUTPUT_DIR = fullfile(data_dir, 'pitch_c_sweep', SWEEP_TRIAL_FOLDER);
SWEEP_DYNAMIC_RANGE_DB = 40;                % same as compare plots

if RUN_SWEEP
    trial_dir = fullfile(data_dir, SWEEP_TRIAL_FOLDER);
    if ~isfolder(trial_dir)
        error('run_manual_das_compare:missingTrial', 'Trial folder not found: %s', trial_dir);
    end
    if ~isfolder(SWEEP_OUTPUT_DIR)
        mkdir(SWEEP_OUTPUT_DIR);
    end

    [rf, ~, meta] = wulpus_load_trial(trial_dir);

    if isempty(ACTIVE_ELEMENT_INDICES)
        active_idx = (1:8)';
    else
        active_idx = unique(round(ACTIVE_ELEMENT_INDICES(:)), 'stable');
        if any(active_idx < 1) || any(active_idx > 8) || any(active_idx ~= floor(active_idx))
            error('run_manual_das_compare:invalidActiveSet', ...
                'active_element_indices must be integers in [1, 8].');
        end
        active_idx = sort(active_idx);
    end

    if APODIZATION_ENABLED && USE_HANNING
        apod_window = 'hanning';
    else
        apod_window = 'none';
    end

    nPitch = numel(PITCH_M_VALUES);
    nC = numel(C_M_VALUES);
    nComb = nPitch * nC;
    fprintf('=== Pitch / c sweep ===\n');
    fprintf('Trial:  %s\n', SWEEP_TRIAL_FOLDER);
    fprintf('Output: %s\n', SWEEP_OUTPUT_DIR);
    fprintf('Sweep:  %d pitch x %d c = %d combinations\n\n', nPitch, nC, nComb);

    combo = 0;
    for iPitch = 1:nPitch
        pitch_m = PITCH_M_VALUES(iPitch);
        [x_el_all, ~, ~, ~] = wulpus_element_positions(8, pitch_m);
        physical_half_width_m = max(abs(x_el_all(active_idx)));

        for iC = 1:nC
            combo = combo + 1;
            c_m = C_M_VALUES(iC);
            meta.c = c_m;

            tStart = tic;
            fprintf('[%d/%d] pitch=%.0f um, c=%.0f m/s ... ', ...
                combo, nComb, pitch_m * 1e6, c_m);
            [bmode, x_axis, z_axis] = manual_das_sa(rf, meta, ...
                'pitch', pitch_m, ...
                'lateral_fov_scale', LATERAL_FOV_SCALE, ...
                'apodization_enabled', APODIZATION_ENABLED, ...
                'apodization_window', apod_window, ...
                'f_number', 1.7, ...
                'active_element_indices', active_idx');

            base = sprintf('%s_pitch%0.fum_c%0.f', SWEEP_TRIAL_FOLDER, pitch_m * 1e6, c_m);
            title_str = sprintf('%s — pitch %.0f µm, c %.0f m/s', ...
                SWEEP_TRIAL_FOLDER, pitch_m * 1e6, c_m);

            save_bmode_figure(bmode, x_axis, z_axis, title_str, ...
                fullfile(SWEEP_OUTPUT_DIR, [base '_equal.png']), true, ...
                physical_half_width_m, BMODE_DEPTH_TRIM_MM, SWEEP_DYNAMIC_RANGE_DB);

            save_bmode_figure(bmode, x_axis, z_axis, title_str, ...
                fullfile(SWEEP_OUTPUT_DIR, [base '_regular.png']), false, ...
                physical_half_width_m, BMODE_DEPTH_TRIM_MM, SWEEP_DYNAMIC_RANGE_DB);

            fprintf('done (%.1f s)\n', toc(tStart));
        end
    end

    fprintf('\nSaved %d PNG pairs to %s\n', nComb, SWEEP_OUTPUT_DIR);
end

function save_bmode_figure(bmode, x_axis, z_axis, title_str, out_path, equal_mm_scale, ...
        physical_half_width_m, depth_trim_mm, dynamic_range_db)
    fig = figure('Visible', 'off', 'Color', 'w');
    ax = axes(fig);
    wulpus_show_bmode(ax, bmode, x_axis, z_axis, title_str, dynamic_range_db, ...
        'physical_half_width_m', physical_half_width_m, ...
        'equal_mm_scale', equal_mm_scale, ...
        'depth_trim_mm', depth_trim_mm);
    exportgraphics(fig, out_path, 'Resolution', 150);
    close(fig);
end
