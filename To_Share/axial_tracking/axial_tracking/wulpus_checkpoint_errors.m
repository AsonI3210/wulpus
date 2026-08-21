function err_tbl = wulpus_checkpoint_errors(extracted, checkpoints, params)
%WULPUS_CHECKPOINT_ERRORS Absolute and Δ-from-start errors vs tube GT model.
%
%   err_tbl = wulpus_checkpoint_errors(extracted, checkpoints)
%   err_tbl = wulpus_checkpoint_errors(extracted, checkpoints, params)
%
%   extracted    - table from wulpus_extract_checkpoints
%   checkpoints  - struct with volume_ml (+ frames already used upstream)
%   params       - optional wulpus_tube_gt_params() override
%
%   Long table columns:
%     tx_rx_id, checkpoint, metric,
%     us_abs, gt_abs, abs_err,
%     us_delta, gt_delta, delta_err
%
%   Metrics: od, id, top_thickness, bottom_thickness
%   Top/bottom US thickness are each compared to the same model thickness.

if nargin < 2
    error('wulpus_checkpoint_errors:missingArgs', ...
        'extracted and checkpoints are required');
end
if nargin < 3 || isempty(params)
    params = wulpus_tube_gt_params();
end
if ~istable(extracted)
    error('wulpus_checkpoint_errors:badExtracted', 'extracted must be a table');
end
if ~isfield(checkpoints, 'volume_ml') || isempty(checkpoints.volume_ml)
    error('wulpus_checkpoint_errors:missingVolume', ...
        'checkpoints.volume_ml is required for mid GT');
end

V_mid = double(checkpoints.volume_ml);
if ~isfinite(V_mid) || V_mid < 0
    error('wulpus_checkpoint_errors:badVolume', 'volume_ml must be finite and >= 0');
end

gt0 = wulpus_tube_gt_model(0, params);
gt_mid = wulpus_tube_gt_model(V_mid, params);

metric_defs = { ...
    'od', 'overall_diameter_mm', 'od_mm'; ...
    'id', 'internal_diameter_mm', 'id_mm'; ...
    'top_thickness', 'top_thickness_mm', 'thickness_mm'; ...
    'bottom_thickness', 'bottom_thickness_mm', 'thickness_mm'};

tx_ids = unique(extracted.tx_rx_id, 'stable');
tx_ids = tx_ids(:)';
cp_names = {'start', 'mid', 'end'};

n_est = numel(tx_ids) * numel(cp_names) * size(metric_defs, 1);
tx_rx_id = zeros(n_est, 1);
checkpoint = strings(n_est, 1);
metric = strings(n_est, 1);
us_abs = nan(n_est, 1);
gt_abs = nan(n_est, 1);
abs_err = nan(n_est, 1);
us_delta = nan(n_est, 1);
gt_delta = nan(n_est, 1);
delta_err = nan(n_est, 1);

row = 0;
for i = 1:numel(tx_ids)
    tid = tx_ids(i);
    ch = extracted(extracted.tx_rx_id == tid, :);

    start_row = ch(ch.checkpoint == "start", :);
    if isempty(start_row)
        start_vals = struct( ...
            'overall_diameter_mm', NaN, ...
            'internal_diameter_mm', NaN, ...
            'top_thickness_mm', NaN, ...
            'bottom_thickness_mm', NaN);
    else
        start_vals = table2struct(start_row(1, :));
    end

    for j = 1:numel(cp_names)
        cp = cp_names{j};
        cp_row = ch(ch.checkpoint == string(cp), :);
        if isempty(cp_row)
            us_vals = struct( ...
                'overall_diameter_mm', NaN, ...
                'internal_diameter_mm', NaN, ...
                'top_thickness_mm', NaN, ...
                'bottom_thickness_mm', NaN);
        else
            us_vals = table2struct(cp_row(1, :));
        end

        if strcmp(cp, 'mid')
            gt_cp = gt_mid;
        else
            gt_cp = gt0;
        end

        for m = 1:size(metric_defs, 1)
            row = row + 1;
            m_name = metric_defs{m, 1};
            us_field = metric_defs{m, 2};
            gt_field = metric_defs{m, 3};

            u = us_vals.(us_field);
            g = gt_cp.(gt_field);
            u0 = start_vals.(us_field);
            g0 = gt0.(gt_field);

            tx_rx_id(row) = tid;
            checkpoint(row) = cp;
            metric(row) = m_name;
            us_abs(row) = u;
            gt_abs(row) = g;
            abs_err(row) = u - g;
            us_delta(row) = u - u0;
            gt_delta(row) = g - g0;
            delta_err(row) = (u - u0) - (g - g0);
        end
    end
end

err_tbl = table( ...
    tx_rx_id(1:row), checkpoint(1:row), metric(1:row), ...
    us_abs(1:row), gt_abs(1:row), abs_err(1:row), ...
    us_delta(1:row), gt_delta(1:row), delta_err(1:row), ...
    'VariableNames', { ...
        'tx_rx_id', 'checkpoint', 'metric', ...
        'us_abs', 'gt_abs', 'abs_err', ...
        'us_delta', 'gt_delta', 'delta_err'});
end
