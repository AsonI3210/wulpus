function err_tbl = chloc_attach_delta_err(tracks, checkpoints, params)
%CHLOC_ATTACH_DELTA_ERR Mid ΔOD error vs the physical model (axsimple scoring).
%
%   err_tbl = chloc_attach_delta_err(tracks, checkpoints)
%   err_tbl = chloc_attach_delta_err(tracks, checkpoints, params)
%
%   Returns axsimple_score_od columns. If volume_ml is missing, delta_err
%   is NaN and scored is false.

if nargin < 2
    error('chloc_attach_delta_err:missingArgs', ...
        'tracks and checkpoints are required');
end
if nargin < 3 || isempty(params)
    params = axsimple_gt_params();
end

[~, od] = axsimple_extract_od(tracks, checkpoints);

V_ml = NaN;
if isstruct(checkpoints) && isfield(checkpoints, 'volume_ml') ...
        && ~isempty(checkpoints.volume_ml)
    V_ml = double(checkpoints.volume_ml(1));
end
if ~isfinite(V_ml)
    n = height(od);
    err_tbl = table( ...
        od.tx_rx_id, false(n, 1), ...
        od.od_start, od.od_mid, od.od_end, ...
        od.us_delta, nan(n, 1), nan(n, 1), ...
        od.od_mid, nan(n, 1), nan(n, 1), ...
        'VariableNames', { ...
            'tx_rx_id', 'scored', ...
            'od_start', 'od_mid', 'od_end', ...
            'us_delta', 'gt_delta', 'delta_err', ...
            'us_abs_mid', 'gt_abs_mid', 'abs_err'});
    return;
end

err_tbl = axsimple_score_od(od, V_ml, params);
end
