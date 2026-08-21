%% Parallel-track launcher: one trial at a time (ΔOD only).
% Independent of run_phase2_all.
%
% From MATLAB: cd to To_Share/axial_tracking/, then run this script.
% Point trial_data_path at a ZIP or folder that already has
% gates + tracks + checkpoints. Change the path and re-run for the next trial.
% Each trial writes its own folder under out_simple/<trial_id>/.

%% --- User settings ---
trial_data_path = 'data/Aug11-17mlStraight_3';  % ZIP or folder
track_method = '';       % 'peak', 'xcorr', or '' (auto)
trial_id = '';           % blank -> folder / zip name
volume_ml = NaN;         % NaN -> checkpoints.json
l_m = NaN;               % NaN -> axsimple_gt_params (0.72 m)
make_plots = true;
show_outputs = true;     % open the trial output folder
rank_by = 'p2p';   % 'delta_err' | 'p2p' | 'prominence' | 'gate_snr'

%% --- Run ---
this_dir = fileparts(mfilename('fullpath'));
if isempty(this_dir)
    this_dir = pwd;
end
addpath(fullfile(this_dir, 'axial_simple'));
axsimple_setup();

opts = struct();
opts.track_method = track_method;
opts.trial_id = trial_id;
opts.make_plots = make_plots;
opts.show_outputs = show_outputs;
opts.rank_by = rank_by;
if isfinite(volume_ml)
    opts.volume_ml = volume_ml;
end
params = axsimple_gt_params();
if isfinite(l_m)
    params.l_m = l_m;
end
opts.params = params;

result = axsimple_run_trial(trial_data_path, opts); %#ok<NASGU>
