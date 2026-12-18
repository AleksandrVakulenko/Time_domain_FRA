%TEMPERATURE_DATA Temperature samples associated with one measurement.
%   Obj = TDFRA_fit_core.Temperature_data creates an empty container for
%   relative sample times and up to two temperature channels.
%
%   PROPERTIES
%       time   - Double array of relative times, seconds. For Aster acquisition,
%                zero corresponds to the first acquired sample. A single LCR
%                sample uses time = 0.
%       temp_a - Double array of temperatures from channel A, kelvin.
%       temp_b - Double array reserved for channel B, kelvin. It is currently
%                not populated by the acquisition functions.
%
%   See also TDFRA_fit_core.Misc_data, TDFRA_fit_core.Time_data.

classdef Temperature_data

    properties (Access = public)
        time double = []
        temp_a double = []
        temp_b double = []
    end

end