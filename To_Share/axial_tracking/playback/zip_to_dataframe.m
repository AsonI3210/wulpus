function [df, config] = zip_to_dataframe(data_path)
%ZIP_TO_DATAFRAME Load WULPUS measurement table from a ZIP or unzipped folder.
%
%   Accepts:
%     - path to a .zip containing data.parquet + config-*.json
%     - path to a folder that already contains those files (UI export unzipped)
%     - path to a data.parquet file (config looked up in the same folder)

if isfolder(data_path)
    source_dir = data_path;
    cleanup = []; %#ok<NASGU>
elseif isfile(data_path) && endsWith(lower(data_path), '.zip')
    temp_dir = tempname;
    cleanup = onCleanup(@() rmdir(temp_dir, 's'));
    unzip(data_path, temp_dir);
    source_dir = temp_dir;
elseif isfile(data_path) && endsWith(lower(data_path), '.parquet')
    source_dir = fileparts(data_path);
    cleanup = []; %#ok<NASGU>
else
    error('zip_to_dataframe:invalidPath', ...
        ['Expected a .zip, a folder with data.parquet, or a data.parquet path.\n', ...
         'Got: %s'], data_path);
end

parquet_path = fullfile(source_dir, 'data.parquet');
if ~isfile(parquet_path)
    error('zip_to_dataframe:missingParquet', ...
        'No data.parquet found in: %s', source_dir);
end

df_flat = parquetread(parquet_path);

meta_cols = {'tx', 'rx', 'aq_number', 'tx_rx_id', 'log_version'};
all_cols = df_flat.Properties.VariableNames;
sample_cols = setdiff(all_cols, meta_cols, 'stable');

sample_nums = cellfun(@str2double, sample_cols);
[~, sort_idx] = sort(sample_nums);
sample_cols = sample_cols(sort_idx);

n_rows = height(df_flat);
measurement_cell = cell(n_rows, 1);
for i = 1:n_rows
    measurement_cell{i} = table2array(df_flat(i, sample_cols))';
end

df = table();
df.measurement = measurement_cell;
df.tx = df_flat.tx;
df.rx = df_flat.rx;
df.aq_number = df_flat.aq_number;

if ismember('tx_rx_id', all_cols)
    df.tx_rx_id = df_flat.tx_rx_id;
else
    df.tx_rx_id = (0:n_rows - 1)';
end

if ismember('log_version', all_cols)
    df.log_version = df_flat.log_version;
else
    df.log_version = ones(n_rows, 1);
end

json_files = dir(fullfile(source_dir, 'config-*.json'));
if ~isempty(json_files)
    json_path = fullfile(json_files(1).folder, json_files(1).name);
    config = jsondecode(fileread(json_path));
else
    config = struct();
end
end
