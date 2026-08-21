function weights = wulpus_compute_apod_weights(x_pos, x_focus, z, f_number, window, pitch)
%WULPUS_COMPUTE_APOD_WEIGHTS F-number aperture mask + optional Hanning taper.
%
%   weights = wulpus_compute_apod_weights(x_pos, x_focus, z, f_number, window)
%   weights = wulpus_compute_apod_weights(..., pitch)  % optional element pitch [m]
%
%   x_pos    - element lateral positions [m], length N
%   x_focus  - focal point lateral coordinate [m]
%   z        - focal depth [m]
%   f_number - F-number (z/(2*F) half-width); <=0 uses full aperture
%   window   - 'hanning' or 'none'
%   pitch    - if given, half-aperture is at least 1.5*pitch (avoids 1-element
%              aperture in the near field, which causes grating/diamond artifacts)
%
%   Matches logic in wulpus-frontend/src/beamforming.ts (computeApertureWeights).

arguments
    x_pos (:, 1) double
    x_focus (1, 1) double
    z (1, 1) double
    f_number (1, 1) double = 1.7
    window (1, :) char = 'hanning'
    pitch (1, 1) double = 0
end

n = numel(x_pos);
weights = zeros(n, 1);

if z <= 0
    return;
end

if f_number > 0
    half_aperture = z / (2 * f_number);
    if pitch > 0
        half_aperture = max(half_aperture, 1.5 * pitch);
    end
    active_mask = abs(x_pos - x_focus) <= half_aperture;
else
    active_mask = true(n, 1);
end

active_idx = find(active_mask);
if isempty(active_idx)
    active_idx = (1:n)';
end

[~, order] = sort(x_pos(active_idx));
active_idx = active_idx(order);
n_active = numel(active_idx);

use_hanning = strcmpi(window, 'hanning');
for k = 1:n_active
    idx = active_idx(k);
    if use_hanning && n_active > 1
        w = 0.5 - 0.5 * cos(2 * pi * (k - 1) / (n_active - 1));
    else
        w = 1;
    end
    weights(idx) = w;
end
end
