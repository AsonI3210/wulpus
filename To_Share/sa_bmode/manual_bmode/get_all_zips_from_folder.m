function paths = get_all_zips_from_folder(folder)
%GET_ALL_ZIPS_FROM_FOLDER Return full paths to *.zip files, sorted by name.
files = dir(fullfile(folder, '*.zip'));
if isempty(files)
    error('No ZIP files found in: %s', folder);
end
[~, order] = sort({files.name});
files = files(order);
paths = arrayfun(@(f) fullfile(f.folder, f.name), files, 'UniformOutput', false);
end
