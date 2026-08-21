function w = wulpus_mv_weights(R, a, diagonal_loading)
%WULPUS_MV_WEIGHTS Minimum-variance (Capon) beamformer weights.
%
%   w = wulpus_mv_weights(R, a, diagonal_loading)
%
%   R                 - M×M sample covariance (Hermitian)
%   a                 - M×1 steering vector (typically ones after delay align)
%   diagonal_loading  - fraction δ; loaded R = R + δ·tr(R)/M·I
%
%   Falls back to uniform DAS weights a/sum(a) when M<2 or solve fails.

M = size(R, 1);
w = a / sum(a);

if M < 2
    return;
end

delta = diagonal_loading;
if delta > 0
    R = R + delta * (trace(R) / M) * eye(M);
end

try
    Ra = R \ a;
    denom = a' * Ra;
    if abs(denom) < eps * norm(R, 'fro')
        return;
    end
    w = Ra / denom;
catch
    % keep DAS fallback
end
end
