function wulpus_open_outputs(paths)
%WULPUS_OPEN_OUTPUTS Open CSV / figure outputs in the OS default apps.
%
%   wulpus_open_outputs(paths)
%
%   paths - string array or cellstr of file/folder paths. Missing paths skipped.

if nargin < 1 || isempty(paths)
    return;
end
paths = string(paths(:));
for i = 1:numel(paths)
    p = char(paths(i));
    if isempty(p) || ~(isfile(p) || isfolder(p))
        continue;
    end
    try
        if ispc
            winopen(p);
        elseif ismac
            system(sprintf('open "%s"', p));
        else
            system(sprintf('xdg-open "%s" &', p));
        end
    catch ME
        fprintf('Could not open %s: %s\n', p, ME.message);
    end
end
end
