%TIME_DATA Wall-clock start and end times of a measurement operation.
%   Obj = TDFRA_fit_core.Time_data creates an object with empty timestamps.
%   Obj = TDFRA_fit_core.Time_data(start_time) also sets start_time.
%
%   CONSTRUCTOR INPUTS
%       start_time - Optional datetime value assigned to start_time. Default =
%                    datetime.empty, which leaves both timestamps empty.
%
%   PROPERTIES
%       start_time - datetime value recorded before the measurement operation.
%       end_time   - datetime value recorded after the operation. Both default
%                    to datetime.empty.
%
%   See also TDFRA_fit_core.Misc_data, TDFRA_fit_core.Temperature_data.

classdef Time_data

    methods (Access = public)
        function obj = Time_data(start_time)
            arguments
                start_time datetime = datetime.empty
            end
            if ~isempty(start_time)
                obj.start_time = start_time;
            end
        end
    end

    properties (Access = public)
        start_time datetime = datetime.empty
        end_time datetime = datetime.empty
    end


end