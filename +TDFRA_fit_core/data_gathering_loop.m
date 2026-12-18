%DATA_GATHERING_LOOP Acquire and prefit two-channel time-domain data.
%   [Exit_flag, Ch_data_1, Ch_data_2, Misc_data] = data_gathering_loop( ...
%   Resources, FRA_dev, Freq, Harm_num, Profile, Settings, Fig_or_ax)
%   acquires voltage samples from both channels, applies optional power-line
%   filtering, performs incremental estimations and prefitting, and checks
%   underrange, overrange, timeout and external-stop conditions. Instrument
%   range switching is performed by the caller.
%
%   INPUTS
%       Resources       - Structure with GUI and temperature resources:
%           .stop_button      - Stop-button handle checked during acquisition.
%           .underrange_ind   - Underrange indicator whose UserData stores the
%                               update function; use [] to disable updates.
%           .temp_controller  - Optional temperature controller implementing
%                               get_actual_temp. A dummy controller is ignored.
%           .temp_indicator   - Optional indicator whose UserData stores the
%                               temperature update function.
%       FRA_dev         - Device object providing get_VV and returning time,
%                         channel-1 and channel-2 sample arrays.
%       Freq            - Fundamental frequency, Hz.
%       Harm_num        - Harmonic numbers used during prefitting. Entries
%                         equal to 1 are removed before processing.
%       Profile         - Time-profile structure with times_conf and
%                         accuracy_conf, normally obtained from
%                         TDFRA_fit_core.get_time_config.
%       Settings        - Structure with use_power_line_filter and
%                         channel_settings_1/channel_settings_2. Each channel
%                         structure contains underrange_force, max_ch1_limit,
%                         time_to_underrange, time_to_overrange,
%                         overrange_tolerance and fs.
%       Fig_or_ax       - Optional figure or axes array used for live plots.
%                         Default = [].
%
%   OUTPUTS
%       Exit_flag       - Outcome code:
%                           0   - requested acquisition completed.
%                           30  - maximum acquisition time exceeded.
%                           40  - external stop requested.
%                           101 / 102 - underrange on channel 1 / 2.
%                           201 / 202 - overrange on channel 1 / 2.
%       Ch_data_1       - TDFRA_fit_core.Ch_data_type object containing
%                         channel-1 samples, exclusions, estimations and fit
%                         metadata. Empty when Exit_flag == 40.
%       Ch_data_2       - Same for channel 2. Channel-2 input samples are
%                         inverted before processing.
%       Misc_data       - TDFRA_fit_core.Misc_data object with:
%           .time_data      - Wall-clock start_time and end_time of acquisition.
%           .temp_data      - Temperature samples. time contains seconds from
%                             the first acquired sample; temp_a contains values
%                             returned by get_actual_temp. Without a controller,
%                             these arrays remain empty.
%
%   NOTES
%       Temperature is read at most once every 0.5 s when a controller is
%       available. The metadata container is returned for every exit code,
%       including an external stop. Fitting errors are rethrown.
%
%   See also TDFRA_fit_core.get_time_config,
%            TDFRA_fit_core.fit_two_channels, TDFRA_fit_core.Misc_data,
%            TDFRA_fit_core.Time_data, TDFRA_fit_core.Temperature_data.

function [Exit_flag, Ch_data_1, Ch_data_2, Misc_data] = ...
    data_gathering_loop(Resources, FRA_dev, Freq, Harm_num, Profile, ...
                        Settings, Fig_or_ax)

arguments
    Resources
    FRA_dev
    Freq
    Harm_num
    Profile
    Settings
    Fig_or_ax = []
end

% FIXME: bad check method
if ~isempty(Resources)
    Stop_button = Resources.stop_button;
    Underrange_ind = Resources.underrange_ind;
    if ~isempty(Underrange_ind) && isvalid(Underrange_ind)
        Underrange_ind_set_f = Underrange_ind.UserData;
    else
        Underrange_ind_set_f = [];
    end

    if any(cellfun(@(x) x == "temp_controller", fields(Resources)))
        Temp_ctrl = Resources.temp_controller;
        if isa(Temp_ctrl, "adev_dummy.temp_ctrl")
            Temp_ctrl = [];
        end
    else
        Temp_ctrl = [];
    end

    if any(cellfun(@(x) x == "temp_indicator", fields(Resources)))
        Temp_indicator_set_f = Resources.temp_indicator.UserData;
    else
        Temp_indicator_set_f = [];  
    end

else
    Stop_button = [];
    Underrange_ind_set_f = [];
    Temp_indicator_set_f = [];
end

if ~isempty(Temp_ctrl)
    Temp_check_period = 0.5; % [s] FIXME: magic constant
    Temp_timer = TDFRA_fit_other.Periodic_timer(Temp_check_period);
end

Overrange_request_not_possible = false; % FIXME: debug for Aster


Axes_arr = TDFRA_fit_gui.init_gather_axes(Fig_or_ax);

Period = 1/Freq;
Harm_num(Harm_num == 1) = [];

Use_power_line_filter = Settings.use_power_line_filter;
Channel_settings_1 = Settings.channel_settings_1;
Channel_settings_2 = Settings.channel_settings_2;

% ----------------------------------------------------------------
Underrange_force_1 = Channel_settings_1.underrange_force;
MAX_CH1_LIMIT = Channel_settings_1.max_ch1_limit;
Time_to_underrange_1 = Channel_settings_1.time_to_underrange;
Time_to_overrange_1 = Channel_settings_1.time_to_overrange;
Overrange_tolerance_1 = Channel_settings_1.overrange_tolerance;
Overrange_FAST_tolerance_1 = 0.05; % FIXME: move to Channel_settings_1
Fs = Channel_settings_1.fs; % NOTE: ch2 fs same as ch1

Underrange_force_2 = Channel_settings_2.underrange_force;
MAX_CH2_LIMIT = Channel_settings_2.max_ch1_limit;
Time_to_underrange_2 = Channel_settings_2.time_to_underrange;
Time_to_overrange_2 = Channel_settings_2.time_to_overrange;
Overrange_tolerance_2 = Channel_settings_2.overrange_tolerance;
Overrange_FAST_tolerance_2 = 0.05; % FIXME: move to Channel_settings_2

Times_conf = Profile.times_conf;
Accuracy_conf = Profile.accuracy_conf;

% ----------------------------------------------------------------
Min_FOP = Times_conf.min_fop;
Max_FOP = Times_conf.max_fop;
Period = Times_conf.period;
Time_profile = Times_conf.time_profile; % NOTE: unused

Max_time = Max_FOP*Period;
Min_time = Min_FOP*Period;

if Min_time < 0.1
    % NOTE: paranoid programming
    Min_time = 0.1;
end

Time_to_overrange_max = max([Time_to_overrange_1 Time_to_overrange_2]);
Time_to_underrange_max = max([Time_to_underrange_1 Time_to_underrange_2]);

if Max_time <= Time_to_overrange_max
    Max_time = Time_to_overrange_max*1.05;
end

if Max_time <= Time_to_underrange_max
    Max_time = Time_to_underrange_max*1.05;
end

if Max_time < 0.25 % [s]
    Strategy = struct('do_estimations', false, ...
                      'do_pre_fit', false);
elseif Max_time < 1 % [s]
    Strategy = struct('do_estimations', true, ...
                      'do_pre_fit', false);
else % Max_time >= 1 [s]
    Strategy = struct('do_estimations', true, ...
                      'do_pre_fit', true);
end

Prefit_max_points = 20e3; % FIXME: get from settings
if Freq > 1
    Prefit_max_points = Max_FOP*100;
end
if Freq > 5
    Prefit_max_points = Max_FOP*25;
end
if Freq > 10
    Prefit_max_points = Max_FOP*10;
end
% ----------------------------------------------------------------


% Shared data -------------------------
T_arr = [];
V1_arr = [];
V2_arr = [];
V1_arr_raw = [];
V2_arr_raw = [];
Time_data = TDFRA_fit_core.Time_data(datetime);
Temp_data = TDFRA_fit_core.Temperature_data();

% FIXME: need refactor
Estimations_1 = TDFRA_fit_core.Estimation_type.empty;
Estimations_2 = TDFRA_fit_core.Estimation_type.empty;
Result_1 = TDFRA_fit_core.Result_type.empty;
Result_2 = TDFRA_fit_core.Result_type.empty;

Underrange_1 = true;
Underrange_2 = true;

Overload_1 = struct('range', [], 'count', 0, 'volume', 0);
Overload_2 = struct('range', [], 'count', 0, 'volume', 0);

Overload_FAST_1 = struct('count', 0, 'volume', 0);
Overload_FAST_2 = struct('count', 0, 'volume', 0);

Outliers_range_1 = [];
Outliers_range_2 = [];

Prefit_need_1 = true;
Prefit_need_2 = true;
Prefit_ready_1 = false;
Prefit_ready_2 = false;
% -------------------------------------


% Common data -------------------------
stop = false;
Ready_to_stop = false;
Early_finish_possible = false;
Exit_flag = 0;
First_time = true;
Fit_local_timer = [];
Time_shift = 0;
% -------------------------------------
while ~stop
    %FIXME: debug for fast signal
    pause(0.001);
    
    external_stop = TDFRA_fit_gui.stop_check(Stop_button);
    if external_stop
        Exit_flag = 40; % NOTE: external break
        break;
    end

    if Overrange_request_not_possible
        [T_part, V1_part, V2_part] = FRA_dev.get_VV();
    else
        [T_part, V1_part, V2_part, ~, Overrange] = FRA_dev.get_VV();
        if ~isempty(Overrange) && ~First_time
            Overrange_ADC_1_part = Overrange.adc_1;
            Overrange_ADC_2_part = Overrange.adc_2;
%             Overrange_ADC_1 = [Overrange_ADC_1 Overrange_ADC_1_part];
%             Overrange_ADC_2 = [Overrange_ADC_2 Overrange_ADC_2_part];
            N1 = numel(find(Overrange_ADC_1_part));
            N2 = numel(find(Overrange_ADC_2_part));
%             if N1 > 0 || N2 > 0
%             end
            Overload_FAST_1.count = Overload_FAST_1.count + N1;
            Overload_FAST_2.count = Overload_FAST_2.count + N2;
%             disp(['--- | N1 = ' num2str(N1) ' | N2 = ' num2str(N2)  '| ---' ...
%                 ' ' num2str(numel(T_arr)) ' ' num2str(numel(T_part)) ...
%                 ' ' num2str(Data_size)])
        end
        Data_size = numel(T_arr) + numel(T_part);
        Overload_FAST_1.volume = Overload_FAST_1.count/Data_size;
        Overload_FAST_2.volume = Overload_FAST_2.count/Data_size;
    end

    V2_part = -V2_part; % FIXME: add setting for inversion CH2 (Aster ch2 inv)

    % FIXME: add max time for empty input
    if isempty(T_part)
        continue
    end
    
    if First_time
        Time_shift = T_part(1);
        First_time = false;
    end
    T_part = T_part - Time_shift;

    T_arr = [T_arr T_part];
    V1_arr_raw = [V1_arr_raw V1_part];
    V2_arr_raw = [V2_arr_raw V2_part];
    
    Time_passed = T_arr(end);
    Periods_counter = Time_passed/Period;

    if ~isempty(Temp_ctrl) && Temp_timer.check()
        Temp_value = Temp_ctrl.get_actual_temp();
        Temp_data.time = [Temp_data.time Time_passed];
        Temp_data.temp_a = [Temp_data.temp_a Temp_value];
        
        % FIXME: add indicator update here
        if ~isempty(Temp_indicator_set_f)
            Temp_indicator_set_f(Temp_value);
        end
    end

    if Time_passed > Min_time && Ready_to_stop
        klog.disp(['Time passed = ' num2str(Time_passed, '%0.1f') ' s ' ...
              'Min time = ' num2str(Min_time, '%0.1f') ' s ' ...
              'GATHERING STOPPED'], "debug_full", "orange");
        stop = true;
    end

    % NOTE: try to make low freq measurements faster
    if Time_profile == "ultra_fast" || Time_profile ==  "common"
        if Early_finish_possible
            klog.disp("Ealy finish!", "debug_full", "orange");
            stop = true;
        end
    elseif Time_profile == "fine"
        if (isempty(Harm_num) || max(Harm_num) <= 2) && Period >= 10
            if Early_finish_possible
                klog.disp("Ealy finish!", "debug_full", "orange");
                stop = true;
            end
        end
    elseif Time_profile == "most_accurate"
        if (isempty(Harm_num) || max(Harm_num) <= 2) && Period >= 500
            if Early_finish_possible
                klog.disp("Ealy finish!", "debug_full", "orange");
                stop = true;
            end
        end
    else

    end


    [Cut_FOP_first_1, Cut_FOP_first_2] = left_cut_volume(Periods_counter);

    if Use_power_line_filter
        [V1_arr, Cut_FOP_filter_1] = TDFRA_fit_core.do_power_line_filter(T_arr, ...
            V1_arr_raw, Fs, Freq);
        [V2_arr, Cut_FOP_filter_2] = TDFRA_fit_core.do_power_line_filter(T_arr, ...
            V2_arr_raw, Fs, Freq);
    else
        V1_arr = V1_arr_raw;
        V2_arr = V2_arr_raw;
        Cut_FOP_filter_1 = 0;
        Cut_FOP_filter_2 = 0;
    end
    Outliers_force_range_1 = TDFRA_fit_core.get_force_outliers(T_arr, Freq, ...
        Cut_FOP_filter_1, Cut_FOP_first_1);
    Outliers_force_range_2 = TDFRA_fit_core.get_force_outliers(T_arr, Freq, ...
        Cut_FOP_filter_2, Cut_FOP_first_2);

    Exclude_range_1 = TDFRA_fit_core.uppend_outliers(T_arr, Outliers_range_1, ...
        Outliers_force_range_1);
    Exclude_range_2 = TDFRA_fit_core.uppend_outliers(T_arr, Outliers_range_2, ...
        Outliers_force_range_2);

%     Exclude_range_1 = TDFRA_fit_core.unite_outliers(Exclude_range_1, Overrange_ADC_1);
%     Exclude_range_2 = TDFRA_fit_core.unite_outliers(Exclude_range_2, Overrange_ADC_2);
%     Exclude_range_1 = Overrange_ADC_1;
%     Exclude_range_2 = Overrange_ADC_2;

    %--------------------------------
    Overload_1.range = abs(V1_arr) > MAX_CH1_LIMIT;
    Overload_1.count = numel(find(Overload_1.range));
    Overload_1.volume = Overload_1.count/numel(V1_arr);
    
    Overload_2.range = abs(V2_arr) > MAX_CH2_LIMIT;
    Overload_2.count = numel(find(Overload_2.range));
    Overload_2.volume = Overload_2.count/numel(V2_arr);

    % FIXME: debug print
    if Overload_1.count > 0
        klog.disp(['Overload Ch 1: ' num2str(Overload_1.volume*100, '%0.2f') ' %'])
    end
    if Overload_2.count > 0
        klog.disp(['Overload Ch 2: ' num2str(Overload_2.volume*100, '%0.2f') ' %'])
    end

    if Overload_FAST_1.count > 0
        klog.disp(['Overload FAST Ch 1: ' num2str(Overload_FAST_1.volume*100, '%0.2f') ' %'])
    end
    if Overload_FAST_2.count > 0
        klog.disp(['Overload FAST Ch 2: ' num2str(Overload_FAST_2.volume*100, '%0.2f') ' %'])
    end

    if Underrange_1
        Underrange_1 = check_underrange(V1_arr, Underrange_force_1);
    end
    if Underrange_2
        Underrange_2 = check_underrange(V2_arr, Underrange_force_2);
    end

    Underrange_ind_set_f_wrapper(Underrange_ind_set_f, Underrange_1, Underrange_2);

    if Underrange_1 && Time_passed > Time_to_underrange_1
        Exit_flag = 101; % NOTE: EF 101: underrange ch1
        break;
    end

    if Underrange_2 && Time_passed > Time_to_underrange_2
        Exit_flag = 102; % NOTE: EF 102: underrange ch2
        break;
    end

    if Time_passed > Time_to_overrange_1 && Overload_1.volume > Overrange_tolerance_1
        Exit_flag = 201; % NOTE: EF 201: overrange ch1
        break;
    end

    if Time_passed > Time_to_overrange_2 && Overload_2.volume > Overrange_tolerance_2
        Exit_flag = 202; % NOTE: EF 202: overrange ch2
        break;
    end

    if Time_passed > Time_to_overrange_1 && Overload_FAST_1.volume > Overrange_FAST_tolerance_1
        Exit_flag = 201; % FIXME: same as above
        break;
    end

    if Time_passed > Time_to_overrange_2 && Overload_FAST_2.volume > Overrange_FAST_tolerance_2
        Exit_flag = 202; % FIXME: same as above
        break;
    end

    if Time_passed > Max_time
        Exit_flag = 30; % NOTE: EF 3: Timeout_max
        break;
    end

    if Strategy.do_estimations
        Estimations_1 = TDFRA_fit_core.do_estimations(Estimations_1, T_arr, V1_arr, ...
            Freq, Periods_counter);

        Estimations_2 = TDFRA_fit_core.do_estimations(Estimations_2, T_arr, V2_arr, ...
            Freq, Periods_counter);
    end
    %--------------------------------


    if Strategy.do_pre_fit
        Prefit_time_scale = 0.9;
    else
        Prefit_time_scale = 1;
    end

    Fit_time_step = prefit_time_step(Period);

    if true && Time_passed > Prefit_time_scale*Min_time && ...
            ( isempty(Fit_local_timer) || (~isempty(Fit_local_timer) && ...
            toc(Fit_local_timer) > Fit_time_step) )
        
        Fit_local_timer = tic;

        Ch_data_1 = TDFRA_fit_core.Ch_data_type(T_arr, V1_arr, Exclude_range_1, Overload_1, ...
            Estimations_1, Times_conf, Accuracy_conf, Fs, Freq, Periods_counter);

        Ch_data_2 = TDFRA_fit_core.Ch_data_type(T_arr, V2_arr, Exclude_range_2, Overload_2, ...
            Estimations_2, Times_conf, Accuracy_conf, Fs, Freq, Periods_counter);

        [Properties_1, Properties_2] = TDFRA_fit_core.get_fit_props(Periods_counter);

        try
            if Prefit_need_1 && ~Prefit_ready_1
                klog.disp('PREFIT CHANNEL 1', 'debug_light')
                [Result_1] = TDFRA_fit_core.fit_one_channels(Ch_data_1, Properties_1, ...
                    Harm_num, Prefit_max_points);
                if ~isempty(Result_1)
                    Outliers_range_1 = TDFRA_fit_core.find_outliers(Ch_data_1, Result_1);
                    Exclude_range_1 = TDFRA_fit_core.unite_outliers(Outliers_range_1, ...
                        Outliers_force_range_1);
                    [Score_1, ~] = TDFRA_fit_viewer.score_calc_ch(Result_1, Accuracy_conf);
                    if Score_1 > 0
                        Prefit_ready_1 = true;
                        Estimations_1 = TDFRA_fit_core.result2estimation(Result_1);
                    end
                    klog.disp(['Score: ' num2str(Score_1)], 'debug_light');
                end
            end

            if Prefit_need_2 && ~Prefit_ready_2
                klog.disp('PREFIT CHANNEL 2', 'debug_light')
                [Result_2] = TDFRA_fit_core.fit_one_channels(Ch_data_2, Properties_2, ...
                    Harm_num, Prefit_max_points);
                if ~isempty(Result_2)
                    Outliers_range_2 = TDFRA_fit_core.find_outliers(Ch_data_2, Result_2);
                    Exclude_range_2 = TDFRA_fit_core.unite_outliers(Outliers_range_2, ...
                        Outliers_force_range_2);
                    [Score_2, ~] = TDFRA_fit_viewer.score_calc_ch(Result_2, Accuracy_conf);
                    if Score_2 > 0
                        Prefit_ready_2 = true;
                        Estimations_2 = TDFRA_fit_core.result2estimation(Result_2);
                    end
                    klog.disp(['Score: ' num2str(Score_2)], 'debug_light');
                end
            end

            if Prefit_need_1 && Prefit_need_2 && Prefit_ready_1 && Prefit_ready_2
                klog.disp('PREFIT CHANNEL 1 AND 2', 'debug_light')
                [Result_1, ~, ~, Result_2, ~, ~] = ...
                    TDFRA_fit_core.fit_two_channels(Ch_data_1, Ch_data_2, Properties_1, ...
                    Properties_2, Harm_num, Prefit_max_points);
                if ~isempty(Result_1) && ~isempty(Result_2)
                    Outliers_range_1 = TDFRA_fit_core.find_outliers(Ch_data_1, Result_1);
                    Exclude_range_1 = TDFRA_fit_core.unite_outliers(Outliers_range_1, ...
                        Outliers_force_range_1);
                    Outliers_range_2 = TDFRA_fit_core.find_outliers(Ch_data_2, Result_2);
                    Exclude_range_2 = TDFRA_fit_core.unite_outliers(Outliers_range_2, ...
                        Outliers_force_range_2);

                    [Score_1, Score2, ~, Max_score] = ...
                        TDFRA_fit_viewer.score_calc(Result_1, Result_2, Accuracy_conf);

                    klog.disp(['--- Scores: ---' newline 'Ch1: ' num2str(Score_1) newline ...
                        'Ch2: ' num2str(Score2) newline '---------------'], 'debug_light')

                    if Score_1 > 0 && Score2 > 0
                        Ready_to_stop = true;
                        Estimations_1 = TDFRA_fit_core.result2estimation(Result_1);
                        Estimations_2 = TDFRA_fit_core.result2estimation(Result_2);
                    end
                    if Score_1 > Max_score/2 && Score_2 > Max_score/2
                        Early_finish_possible = true;
                        klog.disp("Ealy finish possible", "debug_full", "orange");
                    end
                end
            end
        catch err
            warning('fit error')
            rethrow(err); % FIXME: maybe just continue
        end
    end

    if numel(Axes_arr) == 2 && all(isvalid(Axes_arr))
        style_num = 2;

        Ax1 = Axes_arr(1);
        Ax2 = Axes_arr(2);

        TDFRA_fit_viewer.data_gather_plot(Ax1, T_arr, V1_arr, ...
            Exclude_range_1, Result_1, style_num);
        % FIXME: do not toush axes labels and titles
        title(['Ch 1 (PC: ' num2str(Periods_counter, '%0.3f') ')'], 'Parent', Ax1);
        xlabel('t, s', 'Parent', Ax1)
        ylabel('V1, V', 'Parent', Ax1)

        TDFRA_fit_viewer.data_gather_plot(Ax2, T_arr, V2_arr, ...
            Exclude_range_2, Result_2, style_num);
        % FIXME: do not toush axes labels and titles
        title('Ch 2', 'Parent', Ax2);
        xlabel('t, s', 'Parent', Ax2);
        ylabel('V2, V', 'Parent', Ax2);

        drawnow
    else
        % FIXME: debug disp
        % FIXME: what to do here?
        klog.disp(['numel(Axes_arr) = ' num2str(numel(Axes_arr)) ' | ' ...
              'isvalid(Axes_arr) = {' num2str(isvalid(Axes_arr)) '} | ' ...
              'all(isvalid(Axes_arr)) = ' num2str(all(isvalid(Axes_arr)))], "debug_full")
    end
end

Time_data.end_time = datetime;

Misc_data = TDFRA_fit_core.Misc_data;
Misc_data.time_data = Time_data;
Misc_data.temp_data = Temp_data;

if Exit_flag == 40
    Ch_data_1 = TDFRA_fit_core.Ch_data_type.empty();
    Ch_data_2 = TDFRA_fit_core.Ch_data_type.empty();
else
    % NOTE: where are breaks in while loop (so do uppend_outliers one more time)
    Exclude_range_1 = TDFRA_fit_core.uppend_outliers(T_arr, Outliers_range_1, ...
        Outliers_force_range_1);
    Exclude_range_2 = TDFRA_fit_core.uppend_outliers(T_arr, Outliers_range_2, ...
        Outliers_force_range_2);

    if isempty(Estimations_1)
        Estimations_1 = TDFRA_fit_core.do_estimations(TDFRA_fit_core.Estimation_type.empty, ...
            T_arr, V1_arr, Freq, Periods_counter);
    end
    if isempty(Estimations_2)
        Estimations_2 = TDFRA_fit_core.do_estimations(TDFRA_fit_core.Estimation_type.empty, ...
            T_arr, V2_arr, Freq, Periods_counter);
    end

    Ch_data_1 = TDFRA_fit_core.Ch_data_type(T_arr, V1_arr, Exclude_range_1, Overload_1, ...
        Estimations_1, Times_conf, Accuracy_conf, Fs, Freq, Periods_counter);

    Ch_data_2 = TDFRA_fit_core.Ch_data_type(T_arr, V2_arr, Exclude_range_2, Overload_2, ...
        Estimations_2, Times_conf, Accuracy_conf, Fs, Freq, Periods_counter);
end

end




function Fit_time_step = prefit_time_step(Period)
    Fit_time_step = 0.1*Period;
    if Fit_time_step > 10
        Fit_time_step = 10;
    end
    
    if Fit_time_step < 1
        Fit_time_step = 1;
    end
end


function Underrange = check_underrange(V_arr, Underrange_force)
% FIXME: this function should be upgraded and properly tested

if Underrange_force
    Underrange = false;
    return;
end

[Mean, Span, ~, ~] = TDFRA_fit_core.signal_stats(V_arr);

Underrange_level = 0.01; % FIXME: magic constant

% FIXME: bad (maybe) condition
Cond1 = abs(Mean) < Underrange_level;
Cond2 = Span < Underrange_level;
 
% disp(['und_lvl: ' num2str(Underrange_level) newline ...
%     '  Mean = ' num2str(abs(Mean)) ' V' newline ...
%     '  Span = ' num2str(Span) ' V' newline ...
%     'C1 = ' num2str(Cond1) ' C2 = ' num2str(Cond2) newline])

if ~Cond1 && ~Cond2
    Underrange = false;
else
    Underrange = true;
end

end



function [Cut_FOP_first_1, Cut_FOP_first_2] = left_cut_volume(Period_counter)

    % FIXME: magic constants here
    if Period_counter > 10 
        Cut_FOP_first_1 = 0.15*Period_counter;
        Cut_FOP_first_2 = 0.15*Period_counter;
    elseif Period_counter > 5
        Cut_FOP_first_1 = 0.1*Period_counter;
        Cut_FOP_first_2 = 0.1*Period_counter;
    else
        Cut_FOP_first_1 = 0;
        Cut_FOP_first_2 = 0;
    end

end


function Underrange_ind_set_f_wrapper(Underrange_ind_set_f, Underrange_1, Underrange_2)
% FIXME: disp
try
    Underrange_ind_set_f(Underrange_1 || Underrange_2);
catch
    if Underrange_1 && ~Underrange_2
        klog.disp('Underrange on CH1')
    elseif ~Underrange_1 && Underrange_2
        klog.disp('Underrange on CH2')
    elseif Underrange_1 && Underrange_2
        klog.disp('Underrange on CH1 and CH2')
    end
end
end








