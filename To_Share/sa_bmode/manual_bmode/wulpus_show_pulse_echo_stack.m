function info = wulpus_show_pulse_echo_stack(ax, rf_matrix, meta, title_str, dynamic_range_db, varargin)
%WULPUS_SHOW_PULSE_ECHO_STACK Pulse-echo envelope stack (depth x lateral).
%
%   info = wulpus_show_pulse_echo_stack(ax, rf_matrix, meta, title_str)
%   info = wulpus_show_pulse_echo_stack(..., dynamic_range_db)
%   info = wulpus_show_pulse_echo_stack(..., 'physical_half_width_m', half_width_m)
%   info = wulpus_show_pulse_echo_stack(..., 'pitch', pitch_m)
%   info = wulpus_show_pulse_echo_stack(..., 'active_element_indices', idx)
%   info = wulpus_show_pulse_echo_stack(..., 'pair_mode', mode)
%
%   pair_mode:
%     'diagonal' (default) - rf_matrix(:, e, e) per element; one column at lateral x.
%     'all_tx_per_rx'    - all TX for each RX in transducer order; RX-centered
%                          sub-columns (up to n_rx * n_tx columns).

if nargin < 5
    dynamic_range_db = 40;
end

p = inputParser;
p.addParameter('physical_half_width_m', NaN);
p.addParameter('pitch', 905.7e-6);
p.addParameter('active_element_indices', []);
p.addParameter('pair_mode', 'diagonal', @(s) any(strcmpi(s, {'diagonal', 'all_tx_per_rx'})));
p.parse(varargin{:});
physical_half_width_m = p.Results.physical_half_width_m;
pitch = p.Results.pitch;
active_element_indices = p.Results.active_element_indices;
pair_mode = lower(char(p.Results.pair_mode));

Ns = meta.n_samples;
z_axis = ((0:Ns - 1)' / meta.fs) * (meta.c / 2);
depth_mm = z_axis * 1e3;

[x_m, ~, ~, ~] = wulpus_element_positions(meta.n_elements, pitch);

n_elements = meta.n_elements;
if isempty(active_element_indices)
    display_indices = (1:n_elements)';
else
    display_indices = unique(round(active_element_indices(:)), 'stable');
    display_indices = display_indices(display_indices >= 1 & display_indices <= n_elements);
end
[~, sort_order] = sort(x_m(display_indices));
sorted_elements = display_indices(sort_order);

n_cols_per_group = 1;
if strcmp(pair_mode, 'all_tx_per_rx')
    sorted_rx = sorted_elements;
    tx_order = (1:n_elements)';
    n_lateral_cols = numel(sorted_rx) * numel(tx_order);
    sub_pitch_mm = (pitch * 1e3) / (n_elements + 1);
    tx_center_offset = (n_elements + 1) / 2;

    env_stack = nan(Ns, n_lateral_cols);
    x_mm = zeros(1, n_lateral_cols);
    contributor_indices = cell(1, n_lateral_cols);
    n_contributors_per_col = zeros(1, n_lateral_cols);

    n_filled_elements = 0;
    col = 0;
    for irx = 1:numel(sorted_rx)
        r = sorted_rx(irx);
        base_x_mm = x_m(r) * 1e3;
        for itx = 1:numel(tx_order)
            t = tx_order(itx);
            col = col + 1;
            trace = rf_matrix(:, r, t);
            x_mm(col) = base_x_mm + (itx - tx_center_offset) * sub_pitch_mm;
            contributor_indices{col} = [t, r];
            n_contributors_per_col(col) = 1;

            if any(trace)
                env_stack(:, col) = abs(hilbert(trace));
                n_filled_elements = n_filled_elements + 1;
            end
        end
    end

    n_filled_columns = nnz(~isnan(env_stack(1, :)));
    n_total_pairs = n_lateral_cols;
    n_cols_per_group = numel(tx_order);
    full_title = sprintf('%s (%d of %d cols, %d of %d TX-RX pairs)', ...
        title_str, n_filled_columns, n_lateral_cols, n_filled_elements, n_total_pairs);
else
  n_lateral_cols = numel(sorted_elements);

  env_stack = nan(Ns, n_lateral_cols);
  x_mm = zeros(1, n_lateral_cols);
  contributor_indices = cell(1, n_lateral_cols);
  n_contributors_per_col = zeros(1, n_lateral_cols);

  n_filled_elements = 0;
  for ii = 1:n_lateral_cols
    e = sorted_elements(ii);
    if any(rf_matrix(:, e, e))
      n_filled_elements = n_filled_elements + 1;
    end
  end

  for col = 1:n_lateral_cols
    e = sorted_elements(col);
    trace = rf_matrix(:, e, e);
    x_mm(col) = x_m(e) * 1e3;
    contributor_indices{col} = e;
    n_contributors_per_col(col) = 1;

    if any(trace)
      env_stack(:, col) = abs(hilbert(trace));
    end
  end

  n_filled_columns = nnz(~isnan(env_stack(1, :)));
  full_title = sprintf('%s (%d of %d cols, %d of %d active elements)', ...
      title_str, n_filled_columns, n_lateral_cols, n_filled_elements, n_lateral_cols);
end

axes(ax); %#ok<LAXES>
if n_filled_columns == 0
    cla(ax);
    xlabel(ax, 'Lateral [mm]');
    ylabel(ax, 'Depth [mm]');
    title(ax, full_title);
    info = build_info(n_lateral_cols, contributor_indices, n_contributors_per_col, ...
        x_mm, n_filled_elements, n_filled_columns, z_axis, pair_mode, n_cols_per_group);
    return;
end

img = env_stack;
img(isnan(img)) = 0;
img = img / max(img(:) + eps);
img_db = 20 * log10(img + eps);
img_db = max(img_db, -dynamic_range_db);
img_db(isnan(env_stack)) = -dynamic_range_db;

imagesc(ax, x_mm, depth_mm, img_db);
axis(ax, 'xy');
set(ax, 'YDir', 'reverse');
colormap(ax, gray);
caxis(ax, [-dynamic_range_db, 0]);
xlabel(ax, 'Lateral [mm]');
ylabel(ax, 'Depth [mm]');
title(ax, full_title);
colorbar(ax);

if ~isnan(physical_half_width_m)
    hold(ax, 'on');
    x_guide_mm = physical_half_width_m * 1e3;
    y_lims = ylim(ax);
    plot(ax, [-x_guide_mm, -x_guide_mm], y_lims, '--', 'Color', [1 0.4 0], 'LineWidth', 1);
    plot(ax, [x_guide_mm, x_guide_mm], y_lims, '--', 'Color', [1 0.4 0], 'LineWidth', 1);
    hold(ax, 'off');
end

info = build_info(n_lateral_cols, contributor_indices, n_contributors_per_col, ...
    x_mm, n_filled_elements, n_filled_columns, z_axis, pair_mode, n_cols_per_group);
end

function info = build_info(n_lateral_cols, contributor_indices, n_contributors_per_col, ...
    x_mm, n_filled_elements, n_filled_columns, z_axis, pair_mode, n_cols_per_group)
info = struct();
info.pair_mode = pair_mode;
info.lateral_column_indices = 1:n_lateral_cols;
info.contributor_indices = contributor_indices;
info.n_contributors_per_col = n_contributors_per_col;
info.x_mm = x_mm;
info.n_filled_elements = n_filled_elements;
info.n_filled_columns = n_filled_columns;
info.z_axis = z_axis;
info.n_cols_per_group = n_cols_per_group;
end
