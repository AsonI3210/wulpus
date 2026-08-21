function [x_m, y_m, pitch, row_spacing] = wulpus_element_positions(n_elements, pitch)
%WULPUS_ELEMENT_POSITIONS Lateral (x) and elevation (y) positions for 1×8 array.
%
%   [x_m, y_m, pitch, row_spacing] = wulpus_element_positions()
%   [x_m, y_m, pitch, row_spacing] = wulpus_element_positions(n_elements)
%   [x_m, y_m, pitch, row_spacing] = wulpus_element_positions(n_elements, pitch)
%
%   Returns element positions in metres for hardware channels 0..n-1.
%   MATLAB index k corresponds to hardware channel (k-1).
%
%   Physical layout: 8 collinear columns on the transducer face (y = 0).
%   Wire-phantom channel order left to right (0-based):
%     4  3  5  2  6  1  7  0
%
%   x = (-3.5, -2.5, -1.5, -0.5, +0.5, +1.5, +2.5, +3.5) * pitch
%   Default pitch = 905.7 µm (center-to-center spacing)
%   row_spacing = 0 (deprecated; kept for backward-compatible return signature)

arguments
    n_elements (1, 1) double {mustBePositive, mustBeInteger} = 8
    pitch (1, 1) double {mustBePositive} = 905.7e-6
end

row_spacing = 0;

x_m = zeros(n_elements, 1);
y_m = zeros(n_elements, 1);

if n_elements == 0
    return;
end

% 0-based channel IDs; MATLAB index = channel + 1
lateral_order_0based = [4, 3, 5, 2, 6, 1, 7, 0];
n_slots = numel(lateral_order_0based);
x_factors = ((0:n_slots - 1) - (n_slots - 1) / 2);

for slot = 1:n_slots
    ch = lateral_order_0based(slot);
    idx = ch + 1;
    if idx <= n_elements
        x_m(idx) = x_factors(slot) * pitch;
        y_m(idx) = 0;
    end
end

end
