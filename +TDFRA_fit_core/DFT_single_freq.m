
% FIMXE: (2) bad code, need an upgrade
% FIXME: (3) move to Fern::FRA_tools (move to FFT module)

function [Amp, Phi, Mean] = DFT_single_freq(T_arr, V_arr, Freq)
Period = 1./Freq;
Length = T_arr(end) - T_arr(1);

Periods_counter = Length/Period;
% FIXME: why check with 0.98?
% NOTE: at least one full period
if Periods_counter < 0.98
    error('DFT ERROR')
end


Periods_counter = round(Periods_counter);
Length_max = Periods_counter*Period;
T_max = T_arr(1) + Length_max;
range = T_arr < T_max;
T_arr = T_arr(range);
V_arr = V_arr(range);
%     plot(T_arr, V_arr, '--r')

Sin = sin(2*pi*Freq*T_arr);
Cos = cos(2*pi*Freq*T_arr);

Sin = V_arr.*Sin;
Cos = V_arr.*Cos;

Sin_sum = mean(Sin);
Cos_sum = mean(Cos);

% NOTE: this is right eq for phase calc, just adopted to find phase for 
% sin signal: Amp*sin(2*pi*Freq*time + Phase/180*pi);
Cplx = 1i*Cos_sum + 1*Sin_sum;

Amp = abs(Cplx)*2;
Phi = angle(Cplx)/pi*180;
Mean = mean(V_arr);


end