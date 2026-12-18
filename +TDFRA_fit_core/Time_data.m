
% NOTE: data type for start and end time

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