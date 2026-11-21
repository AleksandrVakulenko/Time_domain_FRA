% ------------------------------------------------------------------------------
%
%        ꧁⎝ 𓆩༺✧༻𓆪 ⎠꧂     ⎛⎝( ` ᢍ ´ )⎠⎞ᵐᵘʰᵃʰᵃ  ꧁⎝ 𓆩༺✧༻𓆪 ⎠꧂
%
% ------------------------------------------------------------------------------

function [Result, Residuals, DEBUG] = ...
    any_harm_fit(Time, Signal, Freq, Harm_est, Freq_dev_const)

Lower = [];
StartPoint = [];
Upper = [];

F_dev_str = ['*(' num2str(1+Freq_dev_const/1e6, '%0.8e') ')'];

Eq = '';

HPref = 'r';
if ~isempty(Harm_est)
    for i = 1:numel(Harm_est)
        Status = Harm_est(i).status;
        Hn = Harm_est(i).n;
        HarmN_eq = [HPref num2str(Hn) 'a' '*sin(2*pi*' ...
            num2str(Hn*Freq, '%0.6e') F_dev_str '*x + ' HPref num2str(Hn) 'p' '/180*pi)'];
        Eq = [Eq ' + ' HarmN_eq];
        Lower = [Lower Harm_est(i).amp*0.001 Harm_est(i).phi-180];
        StartPoint = [StartPoint Harm_est(i).amp Harm_est(i).phi];
        Upper = [Upper Harm_est(i).amp*1000 Harm_est(i).phi+180];
    end
else
    error("No harm est is avilable")
end

ft = fittype(Eq, 'independent', 'x', 'dependent', 'y');
opts = fitoptions('Method', 'NonlinearLeastSquares');
opts.TolX = 1e-12; % NOTE: default
opts.TolFun = 1e-12; % default
opts.Display = 'off';

opts.Lower = Lower;
opts.StartPoint = StartPoint;
opts.Upper = Upper;

% FIXME: (2) delete debug section
% NOTE: used in DEL_plot_fit_ST.m
DEBUG.StartPoint = StartPoint;
DEBUG.coeffnames = coeffnames(ft);

[fitresult, gof, output] = fit(Time', Signal', ft, opts);

Residuals = output.residuals';

Error_mult = 3; % NOTE: ± N*std


D = Freq_dev_const;
D_err = 0;


if ~isempty(Harm_est)
    harm_out = struct('n', [], 'amp', [], 'phi', []); % FIXME: (2) use class
    harm_err = struct('n', [], 'amp', [], 'phi', []); % FIXME: (2) use class
    for i = 1:numel(Harm_est)
        hn = Harm_est(i).n;
        harm_out(i).n = hn;
        harm_out(i).amp = get_value(fitresult, [HPref num2str(hn) 'a']);
        harm_out(i).phi = get_value(fitresult, [HPref num2str(hn) 'p']);
        harm_out(i).status = Harm_est(i).status;
        harm_err(i).n = hn;
        harm_err(i).amp = get_error(fitresult, [HPref num2str(hn) 'a'])*Error_mult;
        hany_harm_fitarm_err(i).phi = get_error(fitresult, [HPref num2str(hn) 'p'])*Error_mult;
        harm_err(i).status = Harm_est(i).status;
    end
else
    harm_out = [];
    harm_err = [];
end

Result = TDFRA_fit_core.Result_type;
Result.amp_poly = [];
Result.phi_poly = [];
Result.bg_poly = [];
Result.amp_poly_err = [];
Result.phi_poly_err = [];
Result.bg_poly_err = [];
Result.f_dev_flag = false;
Result.f_dev_ppm = D;
Result.f_dev_ppm_err = D_err;
Result.fit_function = "any_harm_fit";
Result.freq = Freq;
Result.harm = harm_out;
Result.harm_err = harm_err;
Result.estimations = TDFRA_fit_core.Estimation_type.empty();

end







function [Value, Err] = get_value(fitresult, Name)
    CI = confint(fitresult);
    CI = (CI(2, :) - CI(1, :))/2;
    Names = coeffnames(fitresult);
    Names_str = "";
    for i = 1:numel(Names)
        Names_str(i) = string(Names{i});
    end
    ind = find(Names_str == Name);
    if ~isempty(ind)
        Value = fitresult.(Names{ind});
        Err = CI(ind);
    else
        Value = NaN;
        Err = NaN;
    end
end


function Err = get_error(fitresult, Name)
    CI = confint(fitresult);
    CI = (CI(2, :) - CI(1, :))/2;
    Names = coeffnames(fitresult);
    Names_str = "";
    for i = 1:numel(Names)
        Names_str(i) = string(Names{i});
    end
    ind = find(Names_str == Name);
    if ~isempty(ind)
        Err = CI(ind);
    else
        Err = NaN;
    end
end




