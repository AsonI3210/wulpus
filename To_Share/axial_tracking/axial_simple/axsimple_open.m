function axsimple_open(paths)
%AXSIMPLE_OPEN Open files/folders in the OS default app.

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
