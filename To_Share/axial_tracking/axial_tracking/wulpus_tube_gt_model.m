function gt = wulpus_tube_gt_model(V_ml, params)
%WULPUS_TUBE_GT_MODEL Physical lumen/wall model vs injected volume.
%
%   gt = wulpus_tube_gt_model(V_ml)
%   gt = wulpus_tube_gt_model(V_ml, params)
%
%   V_ml may be a scalar or vector (mL injected into the free length).
%   Assumes fixed length, circular cross-section, conserved wall area:
%     r2 = sqrt((pi*r1^2*l + V) / (pi*l))
%     R2 = sqrt(R1^2 - r1^2 + r2^2)
%
%   Returns struct with fields (same size as V_ml):
%     V_ml, id_mm, od_mm, thickness_mm, r2_m, R2_m

if nargin < 1 || isempty(V_ml)
    error('wulpus_tube_gt_model:missingV', 'V_ml is required');
end
if nargin < 2 || isempty(params)
    params = wulpus_tube_gt_params();
end

r1 = params.r1_m;
R1 = params.R1_m;
l = params.l_m;
if ~(isscalar(r1) && isscalar(R1) && isscalar(l) && r1 > 0 && R1 > r1 && l > 0)
    error('wulpus_tube_gt_model:badParams', ...
        'params.r1_m, R1_m, l_m must be positive scalars with R1_m > r1_m');
end

V_ml = double(V_ml);
if any(~isfinite(V_ml(:))) || any(V_ml(:) < 0)
    error('wulpus_tube_gt_model:badV', 'V_ml must be finite and >= 0');
end

V_m3 = V_ml * 1e-6;
r2 = sqrt((pi * r1^2 * l + V_m3) ./ (pi * l));
R2 = sqrt(R1^2 - r1^2 + r2.^2);

gt = struct();
gt.V_ml = V_ml;
gt.r2_m = r2;
gt.R2_m = R2;
gt.id_mm = 2 * r2 * 1e3;
gt.od_mm = 2 * R2 * 1e3;
gt.thickness_mm = (R2 - r2) * 1e3;
end
