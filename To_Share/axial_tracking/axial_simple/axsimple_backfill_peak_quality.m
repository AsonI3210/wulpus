function axsimple_backfill_peak_quality(data_path)
%AXSIMPLE_BACKFILL_PEAK_QUALITY Fill p2p / prominence / gate_snr on peak tracks.
%
%   Scores already-saved peak sample indices from the recording ZIP.
%   Does not re-track. Writes the peak tracks parquet in place.

if nargin < 1 || isempty(data_path)
    error('axsimple_backfill_peak_quality:missingPath', 'data_path is required');
end

pkg_dir = fileparts(mfilename('fullpath'));
script = fullfile(pkg_dir, 'backfill_peak_quality.py');
if ~isfile(script)
    error('axsimple_backfill_peak_quality:missingScript', ...
        'Python helper not found: %s', script);
end

py = local_python();
cmd = sprintf('%s "%s" "%s"', py, script, char(string(data_path)));
fprintf('Backfilling peak-quality scores from RF + saved peaks...\n');
[status, out] = system(cmd);
if strlength(strtrim(string(out))) > 0
    fprintf('%s\n', strtrim(out));
end
if status ~= 0
    error('axsimple_backfill_peak_quality:pythonFailed', ...
        ['Could not compute p2p / prominence / gate_snr from the saved peaks.\n', ...
         'Need the recording ZIP in the trial folder.\n%s'], strtrim(out));
end
end


function py = local_python()
candidates = {'python', 'py -3', 'python3'};
for i = 1:numel(candidates)
    [st, ~] = system(sprintf('%s -c "import pandas, numpy, scipy"', candidates{i}));
    if st == 0
        py = candidates{i};
        return;
    end
end
error('axsimple_backfill_peak_quality:noPython', ...
    'Need Python with pandas, numpy, and scipy on PATH to backfill peak quality.');
end
