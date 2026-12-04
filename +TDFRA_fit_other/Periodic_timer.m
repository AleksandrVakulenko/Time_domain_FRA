


classdef Periodic_timer < handle
properties (Access = private)
    Period = NaN;
    time_obj = NaN;
end

methods
    function obj = Periodic_timer(Period)
        obj.Period = Period;
    end

    function status = check(obj)
        if isnan(obj.time_obj)
            status = true;
            obj.time_obj = tic;
        else
            time_diff = toc(obj.time_obj);
            if time_diff > obj.Period
                status = true;
                obj.time_obj = tic;
            else
                status = false;
            end
        end
    end

end

end




% TEST code:

% PT = TDFRA_fit_other.Periodic_timer(0.5);
% Period = 5;
% stop = false
% Timer = tic;
% while ~stop
%     time = toc(Timer);
%     if time > Period
%         stop = true;
%     end
% 
%     if PT.check()
%         disp('RUN!')
%     end
% end




