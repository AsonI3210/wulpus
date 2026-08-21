function params = axsimple_gt_params()
%AXSIMPLE_GT_PARAMS Physical-model constants (same tube, any trial volume).
%
%   Unloaded silicone tube:
%     ID = 6 mm  -> r1 = 3 mm
%     OD = 12 mm -> R1 = 6 mm
%     l  = 0.72 m (clamped free / expanding length)
%
%   Override fields on the returned struct before calling axsimple_gt_model.

params = struct();
params.r1_m = 3e-3;
params.R1_m = 6e-3;
params.l_m = 0.72;
end
