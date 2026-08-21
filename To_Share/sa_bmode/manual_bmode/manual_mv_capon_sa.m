function [bmode, x_axis, z_axis] = manual_mv_capon_sa(rf_matrix, meta, grid_opts)
%MANUAL_MV_CAPON_SA Receive MV (Capon) spherical synthetic-aperture beamformer.
%
%   Same geometry and shared grid_opts as manual_das_sa_coherent. Per active TX,
%   delay-aligned analytic signals form an M×L snapshot matrix; MV weights
%   minimize output variance with distortionless steering a = ones(M,1).
%   Envelope detection is applied along depth after beamforming: abs(...) per
%   lateral A-line (input traces are analytic via hilbert).
%
%   Element geometry: 1×8 collinear layout via wulpus_element_positions.
%   Round-trip time per image pixel (x, 0, z):
%     tau = (d_tx + d_rx) / c
%
%   Apodization: Hanning taper + F-number on RX gates channels in R (not fixed
%   DAS weights). Falls back to uniform weights when M < 2.
%
%   [bmode, x_axis, z_axis] = manual_mv_capon_sa(rf_matrix, meta)
%   [bmode, x_axis, z_axis] = manual_mv_capon_sa(rf_matrix, meta, grid_opts)
%
%   grid_opts — shared with manual_das_sa_coherent, plus:
%     mv_covariance_window_samples - odd L; 0 = auto max(5, round(1.5*fs/fc))
%     mv_center_freq_hz            - default 2.25e6 (auto window only)
%     mv_diagonal_loading          - default 0.05 (fraction of tr(R)/M)
%
%   Tuning: increase mv_diagonal_loading (0.1–0.2) if speckled/unstable;
%   decrease (0.01) if over-smoothed vs DAS.

arguments
    rf_matrix (:, :, :) double
    meta struct
    grid_opts.nx (1, 1) double = 256
    grid_opts.pitch (1, 1) double = 905.7e-6
    grid_opts.lateral_fov_scale (1, 1) double {mustBePositive} = 1.0
    grid_opts.apodization_enabled (1, 1) logical = true
    grid_opts.apodization_window (1, :) char = 'hanning'
    grid_opts.f_number (1, 1) double = 2
    grid_opts.apodize_transmit (1, 1) logical = false
    grid_opts.active_element_indices (1, :) double = []
    grid_opts.mv_covariance_window_samples (1, 1) double = 0
    grid_opts.mv_center_freq_hz (1, 1) double = 2.25e6
    grid_opts.mv_diagonal_loading (1, 1) double = 0.05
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

L = grid_opts.mv_covariance_window_samples;
if L <= 0
    L = max(5, round(1.5 * fs / grid_opts.mv_center_freq_hz));
end
if mod(L, 2) == 0
    L = L + 1;
end
half_win = (L - 1) / 2;

iq_matrix = zeros(Ns, Nrx, Ntx);
for it = 1:Ntx
    for ir = 1:Nrx
        trace = rf_matrix(:, ir, it);
        if any(trace)
            iq_matrix(:, ir, it) = hilbert(trace);
        end
    end
end

rf_image = zeros(Ns, grid_opts.nx);
sample_ix = (1:Ns)';

use_apod = grid_opts.apodization_enabled;
apod_window = grid_opts.apodization_window;
f_number = grid_opts.f_number;
apodize_tx = grid_opts.apodize_transmit;
mv_delta = grid_opts.mv_diagonal_loading;

for iz = 1:Ns
    z = z_axis(iz);
    if z <= 0
        continue;
    end

    for ix = 1:grid_opts.nx
        x = x_axis(ix);
        acc = 0;
        n_tx = 0;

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

            if use_apod && apodize_tx && apod_tx(it) <= 0
                continue;
            end

            rx_list = [];
            idx_list = [];
            for ir = 1:Nrx
                if ~ismember(ir, active_idx)
                    continue;
                end
                if ~any(iq_matrix(:, ir, it))
                    continue;
                end
                if use_apod
                    if apod_rx(ir) <= 0
                        continue;
                    end
                end

                d_tx = sqrt((x - x_el(it))^2 + y_el(it)^2 + z^2);
                d_rx = sqrt((x - x_el(ir))^2 + y_el(ir)^2 + z^2);
                tau = (d_tx + d_rx) / c;
                idx = (tau - t0) * fs + 1;
                if idx < 1 || idx > Ns
                    continue;
                end
                rx_list(end + 1) = ir; %#ok<AGROW>
                idx_list(end + 1) = idx; %#ok<AGROW>
            end

            M = numel(rx_list);
            if M == 0
                continue;
            end

            X = zeros(M, L);
            x_focal = zeros(M, 1);
            for m = 1:M
                ir = rx_list(m);
                trace = iq_matrix(:, ir, it);
                idx = idx_list(m);
                x_focal(m) = interp1(sample_ix, trace, idx, 'spline', 0);
                X(m, :) = extract_iq_window(trace, round(idx), half_win);
            end

            a = ones(M, 1);
            R = (X * X') / L;
            w = wulpus_mv_weights(R, a, mv_delta);
            acc = acc + w' * x_focal;
            n_tx = n_tx + 1;
        end

        if n_tx > 0
            rf_image(iz, ix) = acc / n_tx;
        end
    end
end

bmode = zeros(Ns, grid_opts.nx);
for ix = 1:grid_opts.nx
    col = rf_image(:, ix);
    if any(col)
        bmode(:, ix) = abs(col);
    end
end
end

function samples = extract_iq_window(trace, center_ix, half_win)
L = 2 * half_win + 1;
samples = zeros(1, L);
Ns = numel(trace);
for l = 1:L
    si = center_ix - half_win + l - 1;
    if si >= 1 && si <= Ns
        samples(l) = trace(si);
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
    error('manual_mv_capon_sa:emptyActiveSet', ...
        'active_element_indices must contain at least one element index.');
end
if any(active_idx < 1) || any(active_idx > n_elements) || any(active_idx ~= floor(active_idx))
    error('manual_mv_capon_sa:invalidActiveSet', ...
        'active_element_indices must be integers in [1, %d].', n_elements);
end
active_idx = sort(active_idx);
end
