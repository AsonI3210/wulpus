function params = wulpus_tube_gt_params()
%WULPUS_TUBE_GT_PARAMS Default physical-model parameters for tube GT.
%
%   params = wulpus_tube_gt_params()
%
%   Unloaded silicone tube (clamped free length):
%     ID = 6 mm  -> r1 = 3 mm
%     OD = 12 mm -> R1 = 6 mm
%     l  = 0.72 m (30 + 30 + 12 cm free / expanding segments)

params = struct();
params.r1_m = 3e-3;
params.R1_m = 6e-3;
params.l_m = 0.72;
end
