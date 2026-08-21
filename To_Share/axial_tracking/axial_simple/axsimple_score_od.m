function err_tbl = axsimple_score_od(od, V_ml, params)
%AXSIMPLE_SCORE_OD Per-channel mid ΔOD error vs the physical model.
%
%   Headline metric:
%     us_delta  = od_mid - od_start
%     gt_delta  = model(V) - model(0)
%     delta_err = us_delta - gt_delta
%
%   Rows with non-finite start or mid OD are kept but scored = false.

if nargin < 2
    error('axsimple_score_od:missingArgs', 'od table and V_ml are required');
end
if nargin < 3 || isempty(params)
    params = axsimple_gt_params();
end

gt0 = axsimple_gt_model(0, params);
gt_mid = axsimple_gt_model(double(V_ml), params);

n = height(od);
gt_od_start = repmat(gt0.od_mm, n, 1);
gt_od_mid = repmat(gt_mid.od_mm, n, 1);
gt_delta = gt_od_mid - gt_od_start;
us_delta = od.us_delta;
delta_err = us_delta - gt_delta;
abs_err = od.od_mid - gt_od_mid;

err_tbl = table( ...
    od.tx_rx_id, od.scored, ...
    od.od_start, od.od_mid, od.od_end, ...
    us_delta, gt_delta, delta_err, ...
    od.od_mid, gt_od_mid, abs_err, ...
    'VariableNames', { ...
        'tx_rx_id', 'scored', ...
        'od_start', 'od_mid', 'od_end', ...
        'us_delta', 'gt_delta', 'delta_err', ...
        'us_abs_mid', 'gt_abs_mid', 'abs_err'});
end
