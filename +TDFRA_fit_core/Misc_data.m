%MISC_DATA Timing and temperature metadata for one measurement point.
%   Obj = TDFRA_fit_core.Misc_data creates a container with public typed
%   properties for acquisition timestamps and temperature samples.
%
%   PROPERTIES
%       time_data - TDFRA_fit_core.Time_data object with wall-clock start_time
%                   and end_time.
%       temp_data - TDFRA_fit_core.Temperature_data object or an empty object
%                   array. It stores relative sample times and temperatures.
%
%   NOTES
%       Misc_data is a data container and defines no additional methods.
%
%   See also TDFRA_fit_core.Time_data, TDFRA_fit_core.Temperature_data.

classdef Misc_data

    properties (Access = public)
        time_data TDFRA_fit_core.Time_data;
        temp_data TDFRA_fit_core.Temperature_data;
    end

end