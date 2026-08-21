%% Channel-position localization: first-wall depth vs channel, one or many trials.
% Independent of run_phase2_all / run_axial_simple scoring launchers.
% Shared I/O only (gates, checkpoints, physical slot, GT ΔOD).
%
% From MATLAB: cd to To_Share/axial_tracking/, edit trial_select, then run this script.
% Outputs go to out_localize/ (does not touch out/ or out_simple/).

%% --- User settings ---
data_root = '';           % blank -> data/
% trial_select = '';        % blank -> all discovered; or one name / cell of names
trial_select = {
    'Aug11-17mlStraight_3'
    'Aug11-12ml_towards_4'
%     'Aug14-TinyWire_4_2'
    };
track_method = 'peak';        % 'peak', 'xcorr', or '' (auto)
depth_frame = 'start';    % 'start' | 'mid' | 'end'  (geometry profile)
fixed_tx = 4;             % fixed-choice baseline (hardware tx_rx_id)
l_m = NaN;                % NaN -> axsimple_gt_params (0.72 m)
make_plots = true;
show_outputs = true;      % open the output folder

%% --- Run ---
this_dir = fileparts(mfilename('fullpath'));
if isempty(this_dir)
    this_dir = pwd;
end
addpath(fullfile(this_dir, 'channel_localize'));
chloc_setup();

opts = struct();
opts.data_root = data_root;
opts.trial_select = trial_select;
opts.track_method = track_method;
opts.depth_frame = depth_frame;
opts.fixed_tx = fixed_tx;
opts.make_plots = make_plots;
opts.show_outputs = show_outputs;
params = axsimple_gt_params();
if isfinite(l_m)
    params.l_m = l_m;
end
opts.params = params;

result = chloc_run(opts); %#ok<NASGU>
