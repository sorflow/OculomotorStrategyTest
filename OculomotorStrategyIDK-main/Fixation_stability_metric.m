% =========================================================================
% FILE: Fixation_stability_metric.m
% =========================================================================
% PURPOSE:
%   Measures FIXATION STABILITY — how steadily the participant holds their
%   gaze after the first saccade on each trial.
%
%   After a simulated blind spot (scotoma) is introduced, participants
%   develop a Preferred Retinal Locus (PRL) — a new spot on the retina
%   they use instead of the damaged fovea. A well-developed PRL results in
%   stable, consistent fixations. This script quantifies that stability
%   using the BCEA (Bivariate Contour Ellipse Area):
%     - Smaller BCEA → more stable fixation → better PRL adaptation
%
%   It also produces a KDE (Kernel Density Estimate) heatmap showing
%   where the participant's eyes spent the most time, normalized across
%   all trials to a common reference frame.
%
% KEY OUTPUTS (saved as PNG images):
%   Fix stab[ID]_histBCEA_fix_deg_adj.png     - Histogram of per-trial BCEA values
%   Fix stab[ID]_boxplotbces_fix.png          - Boxplot of BCEA (outliers removed)
%   Fix stab[ID]_plotBCEAcentr.png            - Scatter of each trial's BCEA center
%   Fix stab[ID]BCEA_fit.png                  - BCEA vs. fixation duration (log-log)
%   Fix stab[ID]BCEA_scatter_adj.png          - BCEA vs. fixation duration (linear)
%   Fix stab[ID]_histBCEA_fix_deg_normlz.png  - Duration-normalized BCEA histogram
%   Fix stab[ID]KDE_nocaption.png             - KDE heatmap (no text)
%   Fix stab[ID]KDE_with_BCEA.png             - KDE heatmap + BCEA value
%
% KEY METRICS COMPUTED:
%   BCEA_area_arcmin     - Per-trial BCEA in arcminutes² (raw)
%   BCEA_area_arcmin_adj - Same, with outliers removed (>mean+2SD excluded)
%   BCEA_area_deg_norm   - BCEA divided by fixation duration (normalized)
%   singletrialBCEA_centered_c - BCEA centered on each trial's own mean fixation
%
% COLOR CODING:
%   RED dot   = that trial's first fixation was INSIDE the scotoma
%   GREEN dot = that trial's first fixation was OUTSIDE the scotoma
%               (participant successfully avoided the blind spot immediately)
%
% REQUIRES (loaded from .mat file):
%   EyeSummary   - struct with per-trial eye movement data
%   TrialNum     - total number of trials as a string (e.g. 'Trial80')
%   wRect        - screen rectangle [x, y, width, height] in pixels
%   ifi          - inter-frame interval (duration of one frame in seconds)
%   pix_deg      - pixels per degree of visual angle (horizontal)
%   pix_deg_vert - pixels per degree of visual angle (vertical)
%   scotomasize  - scotoma diameter in pixels
%   scotomadeg   - scotoma diameter in degrees
%   baseName     - participant/session identifier string
%
% REFERENCE: Maniglia, Visscher & Seitz (Journal of Vision, 2020)
%   Marcello A. Maniglia, 2017-2019
% =========================================================================

%% FIXATION STABILITY

% Add the Functions folder so MATLAB can find the helper functions
addpath([cd '/Functions']);

% Short participant identifier extracted from the filename
subN = baseName(8:17);
name = ['Fixation stability' subN];
subNum = ['Sub ' baseName(8:10) ' Sess ' baseName(16:17) ' '];

firsttrial = 1;
totaltrial = str2num(TrialNum(6:end));  % e.g., 'Trial80' → 80

% ---- FIXATION DURATION THRESHOLD ----
% Only count a gaze period as a "fixation" if it lasts ≥ 133 ms.
% 133 ms = minimum duration used in the literature to define stable fixation.
durationtocallfixation = .133;  % seconds
framestocallfixation = round(durationtocallfixation / ifi);  % same in frames

% This window (in frames) is applied after stimulus onset to avoid
% counting fast reflexive responses as meaningful fixations.
postTargetWindowTime = framestocallfixation;
postTargetWindow = round(postTargetWindowTime);

% ---- SCREEN GEOMETRY ----
Xcenter = wRect(3) / 2;  % screen center, x (pixels)
Ycenter = wRect(4) / 2;  % screen center, y (pixels)
xlimit = (wRect(3)/2) / pix_deg;       % screen half-width in degrees
ylimit = (wRect(4)/2) / pix_deg_vert;  % screen half-height in degrees

% Running list of all fixation coordinates (across trials)
fixcounter = [];

% Grid in degrees for heat-map counting
sampleX = (-xlimit:1:xlimit);
sampleY = (-ylimit:1:ylimit);
heatmatrix = zeros(length(sampleX), length(sampleY));

% ---- SCOTOMA MASK ----
% Binary pixel image: 1 = inside scotoma, 0 = outside
radius = scotomasize(1) / 2;  % scotoma radius in pixels
[sx, sy] = meshgrid(-wRect(3)/2:wRect(3)/2, -wRect(4)/2:wRect(4)/2);
circlePixels = sx.^2 + sy.^2 <= radius.^2;
d = (circlePixels == 1);
newfig = circlePixels;
circlePixels = newfig;

% ---- INITIALIZE PER-TRIAL STORAGE ----
BCEA_data = zeros(totaltrial, 1);     % flag: was BCEA computable for this trial?
correctCounter = zeros(totaltrial, 1);
correcCounter  = zeros(totaltrial, 1);
durationTrial  = zeros(totaltrial, 1); % total frames analyzed per trial
postcounter_c_c = 0;

% ---- KDE SETTINGS ----
% KDE = Kernel Density Estimator: a smooth version of a histogram/heat map.
% npern controls the resolution of the KDE grid (512 × 512 pixels).
npern = 512;
% 3D arrays to store per-trial KDE grids
Kernel_X_centered       = zeros(npern, npern, totaltrial);
Kernel_Y_centered       = zeros(npern, npern, totaltrial);
Kernel_density_centered = zeros(npern, npern, totaltrial);
clear theStart

firstframetarget = [];
% redDot(i) = 1 means the first fixation of trial i was OUTSIDE the scotoma
redDot = nan(totaltrial, 1);


%% ---- MAIN TRIAL LOOP ----
% For each trial, find the first qualifying fixation, then collect
% all eye positions from that moment to the end of the trial.

for i = firsttrial:totaltrial
    TrialNum = strcat('Trial', num2str(i));
    firstfix = 0;

    % Safety: ensure last fixation has a recorded end-frame
    if exist('EyeSummary.(TrialNum).FixationIndices(end,2)') == 0
        EyeSummary.(TrialNum).FixationIndices(end,2) = length(EyeSummary.(TrialNum).EyeData);
    end;

    % Check whether we have any eye data after the target appeared
    if sum(EyeSummary.(TrialNum).EyeData(:,5) >= EyeSummary.(TrialNum).TimeStamps.Stimulus) >= 1

        % Identify which frames occurred after the stimulus appeared
        FramesAfterTargetPresentation = find(EyeSummary.(TrialNum).EyeData(:,5) >= ...
                                             EyeSummary.(TrialNum).TimeStamps.Stimulus);
        firstframetarget = [firstframetarget FramesAfterTargetPresentation(1)];

        % ---- TARGET LOCATION ----
        % Convert target position from degrees to pixels, and to screen coordinates
        Heatmap.(TrialNum).TargetX = EyeSummary.(TrialNum).TargetX * pix_deg;
        Heatmap.(TrialNum).TargetY = EyeSummary.(TrialNum).TargetY * pix_deg;
        tgt_y = Heatmap.(TrialNum).TargetY;
        tgt_x = Heatmap.(TrialNum).TargetX;
        Heatmap.(TrialNum).TargetXRespectToCenter = Xcenter + Heatmap.(TrialNum).TargetX;
        Heatmap.(TrialNum).TargetYRespectToCenter = Ycenter + Heatmap.(TrialNum).TargetY;

        % ---- GET ALL FIXATIONS AFTER TARGET APPEARANCE ----
        clear ww
        ww = EyeSummary.(TrialNum).FixationIndices( ...
             EyeSummary.(TrialNum).FixationIndices(:,1) > FramesAfterTargetPresentation(1), :);
        fcounter{i} = ww;
        clear yw

        % Keep only fixations that are:
        %   (a) long enough (≥ framestocallfixation)
        %   (b) started at least 10 frames after stimulus onset
        yw  = [];  % start frames of all qualifying fixations
        yw2 = [];  % end frames of all qualifying fixations
        if isempty(ww) == 0
            for jid = 1:length(ww(:,1))
                if ww(jid,2) - ww(jid,1) >= framestocallfixation && ...
                   ww(jid,1) > FramesAfterTargetPresentation(1) + 10
                    yw  = [yw  ww(jid,1)];
                    yw2 = [yw2 ww(jid,2)];
                end
            end
        end

        % Find the FIRST qualifying fixation (used as the reference point)
        firstw  = [];
        firstw2 = [];
        if isempty(ww) == 0
            for jiid = 1:length(ww(:,1))
                if ww(jiid,2) - ww(jiid,1) >= framestocallfixation && ...
                   ww(jiid,1) > FramesAfterTargetPresentation(1) + 10
                    firstw  = ww(jiid,1);
                    firstw2 = ww(jiid,2);
                    break  % stop after finding the very first qualifying fixation
                end
            end
        end

        % Storage for fixation start/stop within this trial
        newfixation.(TrialNum).fixStart = [];
        newfixation.(TrialNum).fixStop  = [];

        % Build a list of ALL fixations (not just post-stimulus) that are long enough.
        % This is used to check whether a given fixation was inside or outside scotoma.
        for fiu = 1:length(EyeSummary.(TrialNum).FixationIndices(:,1))
            if EyeSummary.(TrialNum).FixationIndices(fiu,2) - ...
               EyeSummary.(TrialNum).FixationIndices(fiu,1) >= framestocallfixation
                newfixation.(TrialNum).fixStart = [newfixation.(TrialNum).fixStart ...
                                                   EyeSummary.(TrialNum).FixationIndices(fiu,1)];
                newfixation.(TrialNum).fixStop  = [newfixation.(TrialNum).fixStop  ...
                                                   EyeSummary.(TrialNum).FixationIndices(fiu,2)];
            end
        end

        % Only proceed if we have at least 2 qualifying fixations to work with
        if length(newfixation.(TrialNum).fixStart) > 1

            fix = 0;
            cntr = 0;
            counterr = 0;

            % Walk through each qualifying fixation
            for w = 1:length(newfixation.(TrialNum).fixStart)
                totalfixation(i) = w;

                % Eye position at the start of fixation w
                target_x = EyeSummary.(TrialNum).EyeData(newfixation.(TrialNum).fixStart(w), 1);
                target_y = EyeSummary.(TrialNum).EyeData(newfixation.(TrialNum).fixStart(w), 2);

                % Distance from screen center + target offset
                diffx = target_x - (wRect(3)/2 + tgt_x);
                diffy = target_y - (wRect(4)/2 + tgt_y);

                % Only use this fixation if it started after the post-target window
                if newfixation.(TrialNum).fixStart(w) > (FramesAfterTargetPresentation(1) + postTargetWindow)
                    counterr = counterr + 1;
                    firstfix = 1;
                    start = newfixation.(TrialNum).fixStart(w);
                    totalfixation_post(i) = counterr;

                    % Collect ALL eye positions from this first qualifying fixation
                    % to the end of the trial. This is what "fixation stability"
                    % is measured on — the full gaze pattern after settling.
                    cntr = length(EyeSummary.(TrialNum).EyeData(start:end, 1));
                    Heatmap.(TrialNum).OneFixationX(1:cntr) = EyeSummary.(TrialNum).EyeData(start:end, 1);
                    Heatmap.(TrialNum).OneFixationY(1:cntr) = EyeSummary.(TrialNum).EyeData(start:end, 2);
                    durationTrial(i) = cntr;  % number of frames (= duration)
                    theStart(i) = start;

                    % ---- CHECK IF THIS FIRST FIXATION WAS OUTSIDE THE SCOTOMA ----
                    if round(wRect(3)/2+diffx) <= wRect(3) && round(wRect(4)/2+diffy) <= wRect(4) && ...
                       round(wRect(3)/2+diffx) > 0 && round(wRect(4)/2+diffy) > 0
                        if circlePixels(round(wRect(4)/2+diffy), round(wRect(3)/2+diffx)) == 0
                            if yw(counterr) == firstw
                                % The first qualifying fixation was outside scotoma
                                redDot(i) = 1;  % mark for green plotting later
                            end
                        end
                    end

                    break  % only use the FIRST qualifying fixation as the reference
                end
            end

            % ---- COMPUTE TARGET-CENTERED EYE POSITIONS ----
            if isfield(Heatmap.(TrialNum), 'OneFixationX')
                % Remove zero-padding from the arrays
                Heatmap.(TrialNum).OneFixationXClean = ...
                    Heatmap.(TrialNum).OneFixationX(Heatmap.(TrialNum).OneFixationX ~= 0);
                Heatmap.(TrialNum).OneFixationYClean = ...
                    Heatmap.(TrialNum).OneFixationY(Heatmap.(TrialNum).OneFixationY ~= 0);

                % Subtract the target position so all coordinates are
                % relative to where the target was (origin = target)
                offsetTarget.(TrialNum).FixationY = ...
                    Heatmap.(TrialNum).OneFixationYClean - Heatmap.(TrialNum).TargetYRespectToCenter;
                offsetTarget.(TrialNum).FixationX = ...
                    Heatmap.(TrialNum).OneFixationXClean - Heatmap.(TrialNum).TargetXRespectToCenter;

                % Safety: ensure X and Y arrays have the same length
                if length(offsetTarget.(TrialNum).FixationY) ~= length(offsetTarget.(TrialNum).FixationX)
                    if length(offsetTarget.(TrialNum).FixationY) > length(offsetTarget.(TrialNum).FixationX)
                        offsetTarget.(TrialNum).FixationY = ...
                            offsetTarget.(TrialNum).FixationY(1:length(offsetTarget.(TrialNum).FixationX));
                    elseif length(offsetTarget.(TrialNum).FixationY) < length(offsetTarget.(TrialNum).FixationX)
                        offsetTarget.(TrialNum).FixationX = ...
                            offsetTarget.(TrialNum).FixationX(1:length(offsetTarget.(TrialNum).FixationY));
                    end
                end

                % Store the target-centered coordinates for this trial
                coordinates.(TrialNum).trgt = [offsetTarget.(TrialNum).FixationX'  offsetTarget.(TrialNum).FixationY'];
                coordinates.(TrialNum).FixAbs = [(Heatmap.(TrialNum).OneFixationX)' (Heatmap.(TrialNum).OneFixationY)'];
                coordinates.(TrialNum).RelativeToCenter = coordinates.(TrialNum).trgt;

                % Bin each eye position into the heat-map grid
                for ww = 1:length(coordinates.(TrialNum).RelativeToCenter(:,1))
                    degX = coordinates.(TrialNum).RelativeToCenter(ww,1) / pix_deg;
                    degY = coordinates.(TrialNum).RelativeToCenter(ww,2) / pix_deg_vert;

                    for sss = 2:length(sampleX)
                        for dd = 2:length(sampleY)
                            if degX <= sampleX(sss) && degX >= sampleX(sss-1) && ...
                               degY <= sampleY(dd) && degY >= sampleY(dd-1)
                                heatmatrix(sss-1, dd-1) = heatmatrix(sss-1, dd-1) + 1;
                            end
                        end
                    end

                    fixcount = coordinates.(TrialNum).RelativeToCenter(ww,:);
                    BCEA_data(i) = fixcount(1,1);  % flag that this trial has data
                    fixcounter = [fixcounter; fixcount];
                    clear fixcount
                end

                numFixation.(TrialNum).Fix = fix;
            end
        end

    elseif sum(EyeSummary.(TrialNum).EyeData(:,5) >= EyeSummary.(TrialNum).TimeStamps.Stimulus) == 0
        % No frames at all after stimulus → no data for this trial
        numFixation.(TrialNum).Fix = 0;
    end

    % ---- COMPUTE SINGLE-TRIAL BCEA (centered on that trial's own mean) ----
    % This gives a per-trial stability estimate, centered to remove
    % systematic offsets in fixation location.
    if BCEA_data(i) ~= 0
        if length(coordinates.(TrialNum).RelativeToCenter(:,1)) >= 5  % need ≥5 points

            % Convert pixels to degrees
            lax = coordinates.(TrialNum).RelativeToCenter(:,1) / pix_deg;
            lay = coordinates.(TrialNum).RelativeToCenter(:,2) / pix_deg_vert;

            % Compute the mean position (center of this trial's fixation cloud)
            centerzX(i) = mean(lax);
            centerzY(i) = mean(lay);

            % Subtract the mean → now centered on 0,0
            lax_centered_c = lax - centerzX(i);
            lay_centered_c = lay - centerzY(i);

            % Covariance matrix of the centered data
            elllisin_centered_c(:,:,i) = cov(lax_centered_c, lay_centered_c);
            datasing_centered_c = [lax_centered_c lay_centered_c];

            % Eigendecomposition gives us the semi-axes of the BCEA ellipse
            [eigenvec_centered_c, eigenval_centered_c] = eig(elllisin_centered_c(:,:,i));
            d_c_c = sqrt(eigenval_centered_c);

            % Ellipse area = π × semi-axis1 × semi-axis2
            areaEll_centered_c = pi * d_c_c(1) * d_c_c(4);
            areaEllarcmin_centered_c = 3600 * areaEll_centered_c;  % convert to arcmin²
            singletrialBCEA_centered_c(i) = round(areaEllarcmin_centered_c);

            % Compute bandwidth for KDE
            dens_centered_c = std(datasing_centered_c) / length(datasing_centered_c)^(1/10);

            % Set bounding box for KDE (±1 range from the data extent)
            MAX_c_c = max(datasing_centered_c,[],1);
            MIN_c_c = min(datasing_centered_c,[],1);
            Range_centered_c = MAX_c_c - MIN_c_c;
            MAX_XY_c_c = MAX_c_c + Range_centered_c;
            MIN_XY_c_c = MIN_c_c - Range_centered_c;

            % Compute the KDE for this trial (wrapped in try/catch in case of bad data)
            try
                correcCounter(i) = 1;
                [bandwidth_c_c, densitysi_c_c, Xsi_c_c, Ysi_c_c] = ...
                    kde2d_mm(datasing_centered_c, npern, MAX_XY_c_c, MIN_XY_c_c, dens_centered_c);

                Kernel_X_centered(:,:,i)       = Xsi_c_c;
                Kernel_Y_centered(:,:,i)        = Ysi_c_c;
                Kernel_density_centered(:,:,i)  = densitysi_c_c;
                postcounter_c_c = postcounter_c_c + 1;
            catch
            end
        end
    end
end


%% ---- COMPUTE ACROSS-TRIAL BCEA ----
% Now compute one BCEA per trial using ALL eye positions in that trial
% (not just the centered version above).

BCEA_analysis = nan(totaltrial, 1);
for i = firsttrial:totaltrial
    TrialNum = strcat('Trial', num2str(i));
    if BCEA_data(i) ~= 0
        BCEA_analysis(i,1) = mean(coordinates.(TrialNum).RelativeToCenter(:,1));
        BCEA_analysis(i,2) = mean(coordinates.(TrialNum).RelativeToCenter(:,2));
    end
end

BCEA_area_arcmin = nan(totaltrial, 1);  % BCEA in arcminutes²
average_X = nan(totaltrial, 1);         % mean X position of fixations per trial
average_Y = nan(totaltrial, 1);         % mean Y position of fixations per trial
frameNum = nan(totaltrial, 1);          % number of frames analyzed per trial

for i = firsttrial:totaltrial
    TrialNum = strcat('Trial', num2str(i));
    lax = [];
    lay = [];
    if BCEA_data(i) ~= 0
        lax = coordinates.(TrialNum).RelativeToCenter(:,1) / pix_deg;
        lay = coordinates.(TrialNum).RelativeToCenter(:,2) / pix_deg_vert;
        frameNum(i) = length(lax);

        if length(lax) > 2  % need at least 3 points to compute a meaningful BCEA
            ellli = cov(lax, lay);     % 2×2 covariance matrix
            data = [lax lay];
            [eigenvec, eigenval] = eig(ellli);
            d = sqrt(eigenval);
            areaEll = pi * d(1) * d(4);        % ellipse area in deg²
            areaEllarcmin = 3600 * areaEll;    % convert to arcmin²
            BCEA_area_arcmin(i) = areaEllarcmin;
            average_X(i) = mean(lax);
            average_Y(i) = mean(lay);
        end
    end
end


%% ---- OUTLIER REMOVAL ----
% Trials with unusually large BCEA (> mean + 2 standard deviations)
% are flagged as outliers and excluded from the "adjusted" analysis.
% This follows standard practice to prevent a few bad trials from
% inflating the group average.

BCEA_area_arcmin_total = BCEA_area_arcmin;
meanBCEA = nanmean(BCEA_area_arcmin);
std_devBCEA = nanstd(BCEA_area_arcmin);
cutoffBCEA = meanBCEA + (2 * std_devBCEA);  % outlier threshold

% adjustBCEA(i) = 1 → trial i is an outlier (BCEA above threshold)
for uie = 1:totaltrial
    if BCEA_area_arcmin_total(uie) > cutoffBCEA
        adjustBCEA(uie) = 1;
    else
        adjustBCEA(uie) = 0;
    end
end

% Remove NaN values and outliers from the BCEA array
BCEA_area_arcmin = BCEA_area_arcmin_total(~isnan(BCEA_area_arcmin_total));
BCEA_area_arcmin_adj = BCEA_area_arcmin_total(adjustBCEA == 0);  % outliers excluded
BCEA_area_arcmin_adj = BCEA_area_arcmin_adj(~isnan(BCEA_area_arcmin_adj));


%% ---- FIGURE 1: Histograms of BCEA (raw and outlier-adjusted) ----

figure
subplot(1,2,1)
hist(BCEA_area_arcmin);
xlabel('BCEA area (arcmin2)', 'fontsize', 16);
ylabel('# of trials', 'fontsize', 26);
set(gca, 'FontSize', 25)

subplot(1,2,2)
hist(BCEA_area_arcmin_adj);
xlabel('BCEA area (arcmin2) - adj', 'fontsize', 16);  % "adj" = outliers removed
ylabel('# of trials', 'fontsize', 26);
set(gca, 'FontSize', 25)
suptitle(['Sub ' baseName(8:17) 'single trial BCEA adj']);

figure
hist(BCEA_area_arcmin_adj);
xlabel('BCEA area (arcmin2) - adj', 'fontsize', 16);
ylabel('# of trials', 'fontsize', 26);
set(gca, 'FontSize', 26)
title(['Sub ' baseName(8:17) ' single trial BCEA']);
xlabel('BCEA area (arcmin2) - adj', 'fontsize', 16);

figure
hist(BCEA_area_arcmin_adj)
xlabel('BCEA area (arcmin2) - adj', 'fontsize', 16);
ylabel('# of trials', 'fontsize', 26);
set(gca, 'FontSize', 26)
title(['Sub ' baseName(8:17) ' single trial BCEA']);
xlabel('arcmin', 'fontsize', 28);
xlim([0 40000]);

% Remove zero values (trials where BCEA calculation failed)
BCEA_area_arcmin_nozero = BCEA_area_arcmin(BCEA_area_arcmin ~= 0);

% Frame count (fixation duration) cleaned to match the BCEA arrays
frameNum_adj = frameNum(adjustBCEA == 0);
frameNum_clean = frameNum(~isnan(frameNum));
frameNum_clean = frameNum_clean(frameNum_clean ~= 2 & frameNum_clean ~= 0 & frameNum_clean ~= 1);

% Average fixation location across all trials
BCEA_analysis_nozero = BCEA_analysis(~isnan(BCEA_analysis(:,1)),:);
if length(BCEA_analysis_nozero(:,1)) > 1
    BCEA_analysis_average = mean(BCEA_analysis_nozero);
else
    BCEA_analysis_average = BCEA_analysis_nozero;
end

% More cleaned arrays: remove zeros from the adjusted BCEA
BCEA_area_arcmin_nozero_adj = BCEA_area_arcmin_adj(BCEA_area_arcmin_adj ~= 0);
frameNum_clean_adj = frameNum_adj(~isnan(frameNum_adj));
frameNum_clean_adj = frameNum_clean_adj(frameNum_clean_adj ~= 2 & ...
                                        frameNum_clean_adj ~= 0 & ...
                                        frameNum_clean_adj ~= 1);


%% ---- FIGURE 2: BCEA Histograms in degrees² ----
% Convert from arcminutes² to degrees² for intuitive display.
% (1 degree² = 3600 arcminutes²)

figure
subplot(1,2,1)

BCEA_area_deg = BCEA_area_arcmin_nozero ./ 3600;
BCEA_area_deg_full = BCEA_area_arcmin_total ./ 3600;

hist(BCEA_area_deg)
xlabel('BCEA (deg^2)', 'fontsize', 26);
ylabel('# of trials', 'fontsize', 26);
title('BCEA')
set(gca, 'FontSize', 16)
xlim([0 60]);
ylim([0 60]);

subplot(1,2,2)
BCEA_area_deg_adj = BCEA_area_arcmin_nozero_adj ./ 3600;
hist(BCEA_area_deg_adj);
xlabel('BCEA (deg^2) - adj', 'fontsize', 16);
ylabel('# of trials', 'fontsize', 20);
title('BCEA sans outlier')
set(gca, 'FontSize', 16)
xlim([0 60]);
ylim([0 60]);
suptitle(['Sub ' baseName(8:17) ' single trial BCEA adj']);

print(['Fix stab' name '_histBCEA_fix_deg_adj'], '-dpng', '-r300');


%% ---- FIGURE 3: Boxplot of BCEA ----

figure
set(gca, 'FontSize', 28)
G = {'BCEA'};
boxplot(BCEA_area_deg_adj, G);
thenums = num2str(mean(BCEA_area_deg_adj));
text(1, max(BCEA_area_deg_adj)*0.8, ['area: ' thenums(1:end-2) ' deg^2'], 'FontSize', 22)
set(gca, 'FontSize', 28)
ylabel('BCEA (deg^2)', 'fontsize', 28);

print(['Fix stab' name '_boxplotbces_fix'], '-dpng', '-r300');


%% ---- FIGURE 4: Scatter of BCEA centers ----
% Each dot represents the AVERAGE EYE POSITION for one trial.
% If fixation adaptation is developing, these dots should cluster
% in one region outside the scotoma.

figure
poss2 = [-(wRect(3)/2)/pix_deg -(wRect(4)/2)/pix_deg_vert ...
          ((wRect(3)/2)*2)/pix_deg ((wRect(4)/2)*2)/pix_deg_vert];
rectangle('Position', poss2, 'EdgeColor', [1 1 1], 'FaceColor', [1 1 1])
hold on
poss2 = poss2 * 1.2;
poss = [-scotomadeg/2 -scotomadeg/2 scotomadeg scotomadeg];
rectangle('Position', poss, 'Curvature', [1 1], 'EdgeColor', [.8 .8 .8], 'FaceColor', [.8 .8 .8])
hold on
line([-15,15], [0,0], 'LineWidth', 1, 'Color', [.1 .1 .1])
hold on
line([0,0], [-15,15], 'LineWidth', 1, 'Color', [.1 .1 .1])
hold on
viscircles([0 0], 20/2, 'EdgeColor', [.1 .1 .1], 'DrawBackgroundCircle', false, 'LineWidth', 1);
viscircles([0 0], 30/2, 'EdgeColor', [.1 .1 .1], 'DrawBackgroundCircle', false, 'LineWidth', 1);
text(0, -11.5, '10^{\circ} ', 'FontSize', 20)
text(0, -6.5,  '5^{\circ} ',  'FontSize', 20)
text(0, -16.5, '15^{\circ} ', 'FontSize', 20)

% Plot the center of each trial's fixation cloud
average_X_nozero = average_X(~isnan(average_X));
average_Y_nozero = average_Y(~isnan(average_Y));
scatter(average_X_nozero, average_Y_nozero, 10, [0 0 1], 'filled');

% Compute the overall average of trial centers (= estimated PRL location)
averageCenterOfSingleTrialBCEAx = mean(average_X_nozero);
averageCenterOfSingleTrialBCEAy = mean(average_Y_nozero);

xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);
set(gca, 'YDir', 'reverse')
hold on
pbaspect([1.5 1 1]);
set(gca, 'FontSize', 26)

thetitle = [name(1:end-7) ' single-trial BCEA center'];
title(thetitle, 'fontsize', 20);
ylabel('degrees of visual angle', 'fontsize', 28);
xlabel('degrees of visual angle', 'fontsize', 28);

print(['Fix stab' name '_plotBCEAcentr'], '-dpng', '-r300');


%% ---- FIGURES 5 & 6: Correlation of Fixation Duration vs. BCEA ----
% A longer fixation duration should produce a larger BCEA (more time =
% more spread). This plot checks whether that relationship holds.
% Points are shown in LOG scale for better visibility of the relationship.
% Green = first fixation was outside the scotoma; Red = inside.

figure

frameNumms = frameNum * 13;       % convert frames to milliseconds (13 ms/frame)
eyeposnXs = frameNumms ./ 1000;   % convert to seconds

frameNum_cleanms = frameNum_clean * 13;
BCEA_area_deg_nozero = BCEA_area_deg;
frameNum_cleans = frameNum_cleanms ./ 1000;

% Compute square root and log transformations for linear regression
srBCEA_area_deg_nozero = sqrt(BCEA_area_deg_nozero);
srBCEA_area_deg = sqrt(BCEA_area_deg_full);

lgBCEA_area_deg_nozero = log10(BCEA_area_deg_nozero);
lgBCEA_area_deg = log10(BCEA_area_deg_full);

logframeNum_cleanms = log10(frameNum_cleanms);
logframeNumms = log10(frameNumms);

% Plot all points in red, then overplot green for outside-scotoma trials
scatter(logframeNum_cleanms, lgBCEA_area_deg_nozero, [], [1 0 0], 'filled')
coefs = polyfit(logframeNum_cleanms, lgBCEA_area_deg_nozero, 1);  % linear fit

coefsa = num2str(coefs(1));
coefsb = num2str(coefs(2));
coeffic = ['Y= ' coefsa(1:4) 'x + ' coefsb(1:4)];
hold on;
text(max(logframeNum_cleanms)*0.8, max(lgBCEA_area_deg_nozero)*5/3, coeffic)

set(gca, 'FontSize', 22)
scatter(logframeNumms(redDot==1), lgBCEA_area_deg(redDot==1), [], [0 1 0], 'filled')

ylim([-7 7]);
xlim([2 4.5]);
xlabel('fixation duration (log(ms))', 'fontsize', 26);
ylabel('{\surd}BCEA', 'fontsize', 26);
title('BCEA X Fixation Duration')
print(['Fix stab' name 'BCEA_fit'], '-dpng', '-r300');


%% ---- FIGURE 6: Linear scale correlation ----

figure

frameNum_clean_adjs = (frameNum_clean_adj * 13) / 1000;  % convert frames → seconds

BCEA_area_deg_nozero_adj = BCEA_area_deg_adj;
scatter(frameNum_clean_adjs, BCEA_area_deg_nozero_adj, 'filled')
coefs = polyfit(frameNum_clean_adjs, BCEA_area_deg_nozero_adj, 1);
coefsa = num2str(coefs(1));
coefsb = num2str(coefs(2));

if length(coefs) > 4
    coeffic = ['Y= ' coefsa(1:4) 'x + ' coefsb(1:4)];
else
    coeffic = ['Y= ' coefsa 'x + ' coefsb];
end
hold on
text(max(frameNum_clean_adjs)/3, max(BCEA_area_deg_nozero_adj)*2/3, coeffic)

xlabel('fixation duration (sec)', 'fontsize', 26);
ylabel('BCEA (deg^2)', 'fontsize', 26);
title('BCEA sans outlier')
xlim([0 max(frameNum_clean_adjs)*1.1]);
ylim([0 max(BCEA_area_deg_nozero_adj)*1.1]);
hold on; lsline  % add least-squares regression line
print(['Fix stab' name 'BCEA_scatter_adj'], '-dpng', '-r300');


%% ---- FIGURE 7: Duration-Normalized BCEA ----
% Dividing BCEA by fixation duration removes the confound that longer
% trials naturally produce larger BCEA. This normalized metric more
% purely reflects how stable fixation is.

figure
subplot(1,2,1)

for tii = 1:length(BCEA_area_deg)
    BCEA_area_deg_norm(tii) = BCEA_area_deg(tii) / frameNum_cleans(tii);
end

hist(BCEA_area_deg_norm)
set(gca, 'FontSize', 14)
xlabel('BCEA (deg^2)/duration(s)', 'fontsize', 18);
ylabel('# of trials', 'fontsize', 26);
title('BCEA')
xlim([0 60]);
ylim([0 60]);

subplot(1,2,2)

for tii = 1:length(BCEA_area_deg_nozero_adj)
    BCEA_area_deg_adj_norm(tii) = BCEA_area_deg_nozero_adj(tii) / frameNum_clean_adjs(tii);
end

hist(BCEA_area_deg_adj_norm);
xlabel('BCEA (deg^2)/duration(s) - adj', 'fontsize', 18);
ylabel('# of trials', 'fontsize', 26);
title('BCEA sans outlier');
set(gca, 'FontSize', 14);
xlim([0 60]);
ylim([0 60]);
suptitle(['Sub ' baseName(8:17) 'single-trial BCEA normalized']);

print(['Fix stab' name '_histBCEA_fix_deg_normlz'], '-dpng', '-r300');

% Log scale version of normalized BCEA histogram
hist(log10(BCEA_area_deg_norm))
ylabel('# of trials', 'fontsize', 22);
xlabel('BCEA (deg^2)/duration(s)', 'fontsize', 18);
set(gca, 'FontSize', 20)
title('BCEA')
xlim([-3 3]);
ylim([0 35]);

print(['Fix stab' name '_histBCEA_fix_log_normlz'], '-dpng', '-r300');


%% ---- COMPUTE TRIAL DURATION (in seconds) ----

durationTrialSec = durationTrial * ifi;  % frames × sec/frame = seconds
durationTrial_nozero = durationTrialSec(durationTrial ~= 0);  % remove empty trials
averageduration = mean(durationTrial_nozero);

% Outlier removal for duration (± 2 standard deviations)
cutoff_time  = 2 * std(durationTrial_nozero);
cutoff_time2 = -2 * std(durationTrial_nozero);

for icu = firsttrial:totaltrial
    if durationTrialSec(icu) > cutoff_time2 && durationTrialSec(icu) < cutoff_time
        newduration_no_outl(icu) = durationTrialSec(icu);
    end
end

newduration_nozero_nooutl = newduration_no_outl(newduration_no_outl ~= 0);
averagedurationOut = mean(newduration_nozero_nooutl);

ratioTime    = durationTrialSec / averageduration;
ratioTimeOut = newduration_no_outl / averagedurationOut;

for fif = firsttrial:length(ratioTimeOut)
    ratioTimeOut(fif) = ratioTimeOut(fif) * fif;
end


%% ---- COMPUTE THE WEIGHTED AVERAGE KDE ----
% Average all per-trial KDE grids, weighting each by fixation duration.
% This means shorter trials contribute less to the final heat map.
% The result shows where the participant's eyes were most of the time,
% normalized to account for trials of different lengths.

XAverage_c_c_w_a       = zeros(npern, npern);
YAverage_c_c_w_a       = zeros(npern, npern);
densityAverage_c_c_w_a = zeros(npern, npern);
countingo_c_c_w_a = 0;

for shis = firsttrial:totaltrial
    if correcCounter(shis) == 1  % only include trials with a valid KDE
        countingo_c_c_w_a = countingo_c_c_w_a + 1;
        XAverage_c_c_w_a = XAverage_c_c_w_a + Kernel_X_centered(:,:,shis);
        YAverage_c_c_w_a = YAverage_c_c_w_a + Kernel_Y_centered(:,:,shis);
        % Divide by duration so shorter trials have less influence
        densityAverage_c_c_w_a = densityAverage_c_c_w_a + ...
            (Kernel_density_centered(:,:,shis) / durationTrial(shis));
    end
end

% Normalize by number of contributing trials
XAverage_c_c_w_a       = XAverage_c_c_w_a       / countingo_c_c_w_a;
YAverage_c_c_w_a       = YAverage_c_c_w_a       / countingo_c_c_w_a;
densityAverage_c_c_w_a = densityAverage_c_c_w_a / countingo_c_c_w_a;


%% ---- FIGURE 8: KDE Heat Map ----
% Contour plot showing where fixations were most concentrated.
% The KDE is shifted to align with the estimated PRL location
% (average center of all single-trial BCEAs).

figure
poss2 = [-(wRect(3)/2)/pix_deg -(wRect(4)/2)/pix_deg_vert ...
          ((wRect(3)/2)*2)/pix_deg ((wRect(4)/2)*2)/pix_deg_vert];
rectangle('Position', poss2, 'EdgeColor', [1 1 1], 'FaceColor', [1 1 1])
hold on
poss = [-scotomadeg/2 -scotomadeg/2 scotomadeg scotomadeg];
rectangle('Position', poss, 'Curvature', [1 1], 'EdgeColor', [.8 .8 .8], 'FaceColor', [.8 .8 .8])
hold on
line([-15,15], [0,0], 'LineWidth', 1, 'Color', [.1 .1 .1])
hold on
line([0,0], [-15,15], 'LineWidth', 1, 'Color', [.1 .1 .1])
hold on
viscircles([0 0], 20/2, 'EdgeColor', [.1 .1 .1], 'DrawBackgroundCircle', false, 'LineWidth', 1);
viscircles([0 0], 30/2, 'EdgeColor', [.1 .1 .1], 'DrawBackgroundCircle', false, 'LineWidth', 1);
text(0, -11.5, '10^{\circ} ', 'FontSize', 20)
text(0.5, -6.5, '5^{\circ} ', 'FontSize', 20)
text(0, -16.5, '15^{\circ} ', 'FontSize', 20)

% Shift the KDE so it is centered on the estimated PRL location
XAverage_c_c_w_a = XAverage_c_c_w_a + averageCenterOfSingleTrialBCEAx;
YAverage_c_c_w_a = YAverage_c_c_w_a + averageCenterOfSingleTrialBCEAy;

hold on
% Draw 50 contour lines from lowest to highest density
contour3(XAverage_c_c_w_a, YAverage_c_c_w_a, densityAverage_c_c_w_a, 50), hold on
view(2)  % top-down (2D) view
pbaspect([1.5 1 1]);
set(gca, 'FontName', 'Arial');
set(gca, 'YDir', 'reverse');
set(gca, 'FontSize', 26);

name2 = [baseName(8:17) ' KDE_stability_ccent_align_weight'];
title(name2);
hold on
ylabel('degrees of visual angle', 'fontsize', 28);
xlabel('degrees of visual angle', 'fontsize', 28);
xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);

% Save KDE without BCEA text
print(['Fix stab' baseName(8:17) 'KDE_nocaption'], '-dpng', '-r300');

hold on

% ---- Add BCEA value as text on the KDE plot ----
meanBCEA_deg = meanBCEA / 3600;  % convert average BCEA to degrees²
txt10 = num2str(meanBCEA_deg);

if meanBCEA_deg > 10
    txt10 = txt10(1:5);
else
    txt10 = txt10(1:4);
end

text(11, 11, ['BCEA= ' txt10, ' deg^{' num2str(2) '}'], 'FontSize', 20)

% Save final KDE with BCEA annotation
print(['Fix stab' baseName(8:17) 'KDE_with_BCEA'], '-dpng', '-r300');
