
% FIXME: maybe place this to some other Fern module?

function Est_phi = Phase_array_align(Est_phi)

for i = 1:numel(Est_phi)

    if Est_phi(i) > 180
        V = floor(Est_phi(i)/360)*360;
        Est_phi(i) = Est_phi(i) - V;
    end

    if Est_phi(i) < -180
        V = floor(abs(Est_phi(i))/360)*360;
        Est_phi(i) = Est_phi(i) + V;
    end

end


Est_phi_der = diff(Est_phi);
Range_1 = Est_phi_der <= -180;
Range_2 = Est_phi_der >= 180;
Range = false(size(Range_1));
Flag = false;
for k = 1:numel(Range_1)
    if Range_1(k)
        Flag = true;
    elseif Range_2(k)
        Flag = false;
    end
    Range(k) = Flag;
end
if any(Range)
    Est_phi([false Range]) = Est_phi([false Range]) + 360;
end



end
