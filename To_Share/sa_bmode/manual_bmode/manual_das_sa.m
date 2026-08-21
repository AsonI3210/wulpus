function [bmode, x_axis, z_axis] = manual_das_sa(rf_matrix, meta, grid_opts)
%MANUAL_DAS_SA Spherical synthetic-aperture delay-and-sum (no toolbox).
%
%   Element geometry: 1×8 collinear layout via wulpus_element_positions
%   (channels 4-3-5-2-6-1-7-0 left to right; pitch from grid_opts.pitch)
%   Round-trip time per image pixel (x, 0, z):
%     tau = (d_tx + d_rx) / c
%     d_tx = sqrt((x-x_tx)^2 + y_tx^2 + z^2)
%     d_rx = sqrt((x-x_rx)^2 + y_rx^2 + z^2)
%
%   RF is envelope-detected (abs(hilbert)) per channel before summation.
%   Apodization: Hanning taper + F-number on RX only (lateral x gate).
%
%   [bmode, x_axis, z_axis] = manual_das_sa(rf_matrix, meta)
%   [bmode, x_axis, z_axis] = manual_das_sa(rf_matrix, meta, grid_opts)
%
%   grid_opts (optional):
%     nx, pitch (default 905.7e-6) - center-to-center element spacing
%     lateral_fov_scale (default 1.0) - widens imaging grid only; pitch
%       sets physical element positions, lateral_fov_scale only extends
%       x_axis beyond ±3.5*pitch (e.g. 1.33 -> ~9.3*pitch total width)
%     apodization_enabled - default true
%     apodization_window  - 'hanning' (default) or 'none'
%     f_number            - default 1.7 (matches USTB_sidebyside)
%     active_element_indices - MATLAB TX/RX indices to include (default all 1:N)

arguments
    rf_matrix (:, :, :) double
    meta struct
    grid_opts.nx (1, 1) double = 128
    grid_opts.pitch (1, 1) double = 905.7e-6
    grid_opts.lateral_fov_scale (1, 1) double {mustBePositive} = 1.0
    grid_opts.apodization_enabled (1, 1) logical = true
    grid_opts.apodization_window (1, :) char = 'hanning'
    grid_opts.f_number (1, 1) double = 2
    grid_opts.apodize_transmit (1, 1) logical = false
    grid_opts.active_element_indices (1, :) double = []
end

fs = meta.fs;
c = meta.c;
t0 = 0;
if isfield(meta, 't0')
    t0 = meta.t0;
end

[Ns, Nrx, Ntx] = size(rf_matrix);
N = max(Nrx, Ntx);

[x_el, y_el, ~, ~] = wulpus_element_positions(N, grid_opts.pitch);

active_idx = resolve_active_element_indices(grid_opts.active_element_indices, N);

z_axis = ((0:Ns - 1)' / fs) * (c / 2);
pitch = grid_opts.pitch;
half_lateral = max(abs(x_el(active_idx))) * grid_opts.lateral_fov_scale;
x_axis = linspace(-half_lateral, half_lateral, grid_opts.nx);

bmode = zeros(Ns, grid_opts.nx);
sample_ix = (1:Ns)';

use_apod = grid_opts.apodization_enabled;
apod_window = grid_opts.apodization_window;
f_number = grid_opts.f_number;
apodize_tx = grid_opts.apodize_transmit;

% Envelope before DAS (standard B-mode: sum positive amplitudes, not RF lobes).
env_matrix = zeros(Ns, Nrx, Ntx);
for it = 1:Ntx
    if ~ismember(it, active_idx)
        continue;
    end
    for ir = 1:Nrx
        if ~ismember(ir, active_idx)
            continue;
        end
        trace = rf_matrix(:, ir, it);
        if any(trace)
            env_matrix(:, ir, it) = abs(hilbert(trace));
        end
    end
end

for iz = 1:Ns
    z = z_axis(iz);
    if z <= 0
        continue;
    end

    for ix = 1:grid_opts.nx
        x = x_axis(ix);
        acc = 0;
        wsum = 0;

        if use_apod
            apod_rx = wulpus_compute_apod_weights(x_el, x, z, f_number, apod_window, pitch);
            if apodize_tx
                apod_tx = apod_rx;
            end
        end

        for it = 1:Ntx
            if ~ismember(it, active_idx)
                continue;
            end
            for ir = 1:Nrx
                if ~ismember(ir, active_idx)
                    continue;
                end
                trace = env_matrix(:, ir, it);
                if ~any(trace)
                    continue;
                end

                if use_apod
                    w = apod_rx(ir);
                    if apodize_tx
                        w = w * apod_tx(it);
                    end
                    if w <= 0
                        continue;
                    end
                else
                    w = 1;
                end

                d_tx = sqrt((x - x_el(it))^2 + y_el(it)^2 + z^2);
                d_rx = sqrt((x - x_el(ir))^2 + y_el(ir)^2 + z^2);
                tau = (d_tx + d_rx) / c;
                idx = (tau - t0) * fs + 1;
                s = interp1(sample_ix, trace, idx, 'linear', 0);
                acc = acc + w * s;
                wsum = wsum + w;
            end
        end

        if wsum > 0
            bmode(iz, ix) = acc / wsum;
        end
    end
end
end

function active_idx = resolve_active_element_indices(requested, n_elements)
if isempty(requested)
    active_idx = (1:n_elements)';
    return;
end

active_idx = unique(round(requested(:)), 'stable');
if isempty(active_idx)
    error('manual_das_sa:emptyActiveSet', ...
        'active_element_indices must contain at least one element index.');
end
if any(active_idx < 1) || any(active_idx > n_elements) || any(active_idx ~= floor(active_idx))
    error('manual_das_sa:invalidActiveSet', ...
        'active_element_indices must be integers in [1, %d].', n_elements);
end
active_idx = sort(active_idx);
end
