function avg_tbl = axsimple_average(err_tbl)
%AXSIMPLE_AVERAGE Simple mean of finite-channel mid ΔOD (Step 3).
%
%   Mean of us_delta over scored channels. Compared to GT ΔOD and to the
%   best single channel (|delta_err|).

scored = err_tbl(err_tbl.scored & isfinite(err_tbl.us_delta), :);
if isempty(scored)
    error('axsimple_average:noChannels', 'No finite scored channels to average');
end

us_hat = mean(scored.us_delta);
gt_d = scored.gt_delta(1);
delta_err = us_hat - gt_d;
abs_hat = mean(scored.us_abs_mid);
gt_a = scored.gt_abs_mid(1);
abs_err = abs_hat - gt_a;

[best_abs, ibest] = min(abs(scored.delta_err));
best_tx = scored.tx_rx_id(ibest);
beats_best = abs(delta_err) < best_abs;

ids = sprintf('%g,', scored.tx_rx_id);
ids = ids(1:end-1);

avg_tbl = table( ...
    us_hat, gt_d, delta_err, abs_hat, gt_a, abs_err, ...
    height(scored), string(ids), best_tx, best_abs, beats_best, ...
    'VariableNames', { ...
        'us_delta_hat', 'gt_delta', 'delta_err', ...
        'us_abs_hat', 'gt_abs_mid', 'abs_err', ...
        'n_channels', 'tx_rx_ids', 'best_single_tx', ...
        'best_single_abs_delta_err', 'beats_best_single'});
end
