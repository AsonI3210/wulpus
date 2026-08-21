function entry = wulpus_load_tracks_for_snr(data_path)
%WULPUS_LOAD_TRACKS_FOR_SNR Load tracks + mid_frame; backfill peak quality if needed.

if nargin < 1 || isempty(data_path)
    error('wulpus_load_tracks_for_snr:missingPath', 'data_path is required');
end

[gates, tracks, ~] = wulpus_load_gates(data_path, '');
[cps, ~] = wulpus_load_checkpoints(data_path);

method = '';
if isstruct(gates) && isfield(gates, 'track_method') && ~isempty(gates.track_method)
    method = lower(char(string(gates.track_method)));
end
if strcmp(method, 'peak') && ~local_has_p2p(tracks)
    pkg = fileparts(mfilename('fullpath'));
    simple_dir = fullfile(fileparts(pkg), 'axial_simple');
    if isfolder(simple_dir)
        addpath(simple_dir);
    end
    try
        axsimple_backfill_peak_quality(data_path);
        [~, tracks, ~] = wulpus_load_gates(data_path, '');
    catch ME
        warning('wulpus_load_tracks_for_snr:noBackfill', ...
            'Could not backfill peak quality for %s: %s', data_path, ME.message);
    end
end

entry = struct('tracks', tracks, 'mid_frame', cps.mid_frame);
end


function tf = local_has_p2p(tracks)
cols = {'top_outer_p2p', 'top_inner_p2p', 'bottom_inner_p2p', 'bottom_outer_p2p'};
if ~istable(tracks) || height(tracks) == 0
    tf = false;
    return;
end
vars = tracks.Properties.VariableNames;
if any(~ismember(cols, vars))
    tf = false;
    return;
end
any_finite = false;
for i = 1:numel(cols)
    v = tracks.(cols{i});
    for r = 1:numel(v)
        x = v(r);
        if iscell(x)
            x = x{1};
        end
        if ~isempty(x) && isnumeric(x) && isfinite(x)
            any_finite = true;
            break;
        end
    end
    if any_finite
        break;
    end
end
tf = any_finite;
end
