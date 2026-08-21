function [pred, warn_msg] = axsimple_gt_check(err_tbl, V_ml, params)
%AXSIMPLE_GT_CHECK Step 1: is model expansion in the same ballpark as US?
%
%   The model is general (function of V only). This trial supplies V and the
%   US ΔOD values. "Plausible" means the median finite-channel US expansion
%   is not wildly different from model(V) - model(0).
%
%   A mismatch usually means free length l or volume_ml is wrong — not that
%   fusion is bad.

if nargin < 3 || isempty(params)
    params = axsimple_gt_params();
end

gt0 = axsimple_gt_model(0, params);
gtV = axsimple_gt_model(double(V_ml), params);

scored = err_tbl(err_tbl.scored, :);
us = scored.us_delta(isfinite(scored.us_delta));
n_scored = numel(us);

gt_delta_od = gtV.od_mm - gt0.od_mm;
gt_delta_id = gtV.id_mm - gt0.id_mm;
gt_delta_th = gtV.thickness_mm - gt0.thickness_mm;

if n_scored == 0
    us_med = NaN;
    us_min = NaN;
    us_max = NaN;
else
    us_med = median(us);
    us_min = min(us);
    us_max = max(us);
end

% Warn if median US ΔOD is off by > 1 mm and more than 2x the GT magnitude.
thresh = max(1.0, 2 * abs(gt_delta_od));
plausible = n_scored > 0 && isfinite(us_med) && abs(us_med - gt_delta_od) <= thresh;

warn_msg = '';
if n_scored == 0
    warn_msg = 'No finite-channel ΔOD to compare against the model.';
elseif ~plausible
    warn_msg = sprintf([ ...
        'US median ΔOD (%.3f mm) is far from GT ΔOD (%.3f mm). ', ...
        'Check free length l (now %.3f m) and volume_ml (%.3g).'], ...
        us_med, gt_delta_od, params.l_m, V_ml);
end

pred = table( ...
    double(V_ml), params.l_m, gt0.id_mm, gt0.od_mm, gt0.thickness_mm, ...
    gtV.id_mm, gtV.od_mm, gtV.thickness_mm, ...
    gt_delta_id, gt_delta_od, gt_delta_th, ...
    n_scored, us_med, us_min, us_max, plausible, ...
    'VariableNames', { ...
        'volume_ml', 'l_m', 'gt_id0_mm', 'gt_od0_mm', 'gt_th0_mm', ...
        'gt_id_mid_mm', 'gt_od_mid_mm', 'gt_th_mid_mm', ...
        'gt_delta_id', 'gt_delta_od', 'gt_delta_th', ...
        'n_scored', 'us_delta_median', 'us_delta_min', 'us_delta_max', ...
        'plausible'});
end
