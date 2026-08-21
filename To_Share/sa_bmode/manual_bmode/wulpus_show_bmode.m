function wulpus_show_bmode(ax, bmode, x_axis, z_axis, title_str, dynamic_range_db, varargin)
%WULPUS_SHOW_BMODE Log-compressed B-mode image on axes (mm).
%
%   wulpus_show_bmode(ax, bmode, x_axis, z_axis, title_str)
%   wulpus_show_bmode(..., dynamic_range_db)
%   wulpus_show_bmode(..., 'physical_half_width_m', half_width_m)
%   wulpus_show_bmode(..., 'equal_mm_scale', true)
%   wulpus_show_bmode(..., 'depth_trim_mm', 5)
%
%   physical_half_width_m - optional; draws faint vertical lines at ±width
%     when the displayed FOV exceeds the physical aperture half-width.
%   equal_mm_scale - optional; if true, uses 1:1 x/y axis scale in mm.
%   depth_trim_mm - optional; exclude depths below this from display and from
%     the normalization reference (0 = full depth, default).

if nargin < 6
    dynamic_range_db = 40;
end

p = inputParser;
p.addParameter('physical_half_width_m', NaN);
p.addParameter('equal_mm_scale', false);
p.addParameter('depth_trim_mm', 0);
p.parse(varargin{:});
physical_half_width_m = p.Results.physical_half_width_m;
equal_mm_scale = p.Results.equal_mm_scale;
depth_trim_mm = p.Results.depth_trim_mm;

img = abs(bmode);
trim_m = depth_trim_mm * 1e-3;
depth_mask = z_axis >= trim_m;
if ~any(depth_mask)
    error('wulpus_show_bmode:trimTooLarge', ...
        'depth_trim_mm (%.2f) exceeds max depth (%.2f mm).', ...
        depth_trim_mm, max(z_axis) * 1e3);
end
ref_max = max(img(depth_mask, :), [], 'all');
img = img / (ref_max + eps);
img_db = 20 * log10(img + eps);
img_db = max(img_db, -dynamic_range_db);

z_disp = z_axis(depth_mask);
img_db = img_db(depth_mask, :);
hImg = imagesc(ax, x_axis * 1e3, z_disp * 1e3, img_db);
axis(ax, 'xy');
set(ax, 'YDir', 'reverse');  % depth 0 mm at top, increasing downward
colormap(ax, gray);
caxis(ax, [-dynamic_range_db, 0]);
xlabel(ax, 'Lateral [mm]');
ylabel(ax, 'Depth [mm]');
title(ax, title_str);
colorbar(ax);
if equal_mm_scale
    % When forcing 1:1 mm aspect ratio, MATLAB may resample the image.
    % Nearest-neighbor avoids subtle "bowing" artifacts on straight features.
    set(hImg, 'Interpolation', 'nearest');
    daspect(ax, [1 1 1]);
end

if ~isnan(physical_half_width_m) && max(abs(x_axis)) > physical_half_width_m
    hold(ax, 'on');
    x_mm = physical_half_width_m * 1e3;
    y_lims = ylim(ax);
    plot(ax, [-x_mm, -x_mm], y_lims, '--', 'Color', [1 0.4 0], 'LineWidth', 1);
    plot(ax, [x_mm, x_mm], y_lims, '--', 'Color', [1 0.4 0], 'LineWidth', 1);
    hold(ax, 'off');
end
end
