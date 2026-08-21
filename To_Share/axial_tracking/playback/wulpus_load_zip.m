function [df, config, meta] = wulpus_load_zip(data_path, opts)
%WULPUS_LOAD_ZIP Load a WULPUS UI recording (ZIP or unzipped folder) + meta.
%
%   [df, config, meta] = wulpus_load_zip(data_path)
%   [df, config, meta] = wulpus_load_zip(data_path, opts)
%
%   data_path may be:
%     - a .zip file
%     - a folder containing data.parquet + config-*.json
%     - a data.parquet file
%
%   opts:
%     c, f_pass, filter_order, fs, n_samples

arguments
    data_path (1, :) char
    opts.c (1, 1) double = 1170
    opts.f_pass (1, 2) double = [0.4e6, 3.6e6]
    opts.filter_order (1, 1) double = 2
    opts.fs (1, 1) double = NaN
    opts.n_samples (1, 1) double = NaN
end

if ~(isfile(data_path) || isfolder(data_path))
    error('wulpus_load_zip:notFound', 'Recording not found: %s', data_path);
end

[df, config] = zip_to_dataframe(data_path);

fs = 8e6;
n_samples = 400;
meas_period = 321965;  % microseconds (WULPUS default)

if isstruct(config) && isfield(config, 'us_config')
    us = config.us_config;
    if isfield(us, 'sampling_freq') && ~isempty(us.sampling_freq)
        fs = double(us.sampling_freq);
    end
    if isfield(us, 'num_samples') && ~isempty(us.num_samples)
        n_samples = double(us.num_samples);
    end
    if isfield(us, 'meas_period') && ~isempty(us.meas_period)
        meas_period = double(us.meas_period);
    end
end

if ~isnan(opts.fs)
    fs = opts.fs;
end
if ~isnan(opts.n_samples)
    n_samples = opts.n_samples;
end

meta = struct();
meta.fs = fs;
meta.c = opts.c;
meta.n_samples = n_samples;
meta.f_pass = opts.f_pass;
meta.filter_order = opts.filter_order;
meta.meas_period = meas_period;
meta.n_frames = height(df);
meta.zip_path = data_path;  % source path (zip or folder)
end
