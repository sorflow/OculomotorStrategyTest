% =========================================================================
% FILE: saccadic_rereferencing_first_saccade_metrics.m
% =========================================================================
% PURPOSE:
%   Measures SACCADIC RE-REFERENCING — how often a participant's very first
%   eye movement (saccade) after a target appears lands OUTSIDE the simulated
%   blind spot (scotoma).
%
%   When the central part of the visual field is lost, a healthy response is
%   to automatically redirect the eyes so that targets fall on a usable part
%   of the retina (the Preferred Retinal Locus, or PRL). This script
%   measures how consistently that happens on the FIRST saccade of each trial.
%
% KEY OUTPUTS (saved as PNG images):
%   *_fixationdistribution.png      - Scatter of first fixation locations
%                                     (green = outside scotoma, red = inside)
%   *_fixationdistributionBCEA.png  - Same scatter + BCEA ellipse + statistics
%   *_landingBCEA.png               - All fixations combined (blue) + BCEA
%   *landing_kernel.png             - Heat map (KDE) of where eyes landed
%   *outsideonly.png                - Only the successful (green) fixations
%   *insideonly.png                 - Only the failed (red) fixations
%
% KEY METRICS COMPUTED:
%   percentage       - % of trials where the first fixation was outside scotoma
%   averageRTout     - Average reaction time (sec) when first fixation succeeded
%   averageRTin      - Average reaction time (sec) when first fixation failed
%   BCEA (caption)   - Bivariate Contour Ellipse Area of all first fixations
%                      (smaller = more consistent eye movements)
%
% WHAT EACH COLOR MEANS IN THE PLOTS:
%   GREEN dot = first fixation of trial landed OUTSIDE the scotoma (good!)
%   RED dot   = first fixation landed INSIDE the scotoma (target still hidden)
%
% REQUIRES (loaded from .mat file):
%   EyeSummary  - struct containing per-trial eye movement data
%   TrialNum    - total number of trials as a string (e.g., 'Trial80')
%   wRect       - screen rectangle [x, y, width, height] in pixels
%   ifi         - inter-frame interval (duration of one video frame in seconds)
%   pix_deg     - pixels per degree of visual angle (horizontal)
%   pix_deg_vert- pixels per degree of visual angle (vertical)
%   scotomasize - diameter of the simulated scotoma in pixels
%   scotomadeg  - diameter of the simulated scotoma in degrees
%   baseName    - participant/session identifier string
%
% REFERENCE: Maniglia, Visscher & Seitz (Journal of Vision, 2020)
%   Marcello A. Maniglia, 2017-2019
% =========================================================================

%% ---- SETUP ----

% Add the Functions folder to MATLAB's search path so helper functions work
addpath([cd '/Functions']);

% Extract a short participant ID from the filename for use in figure titles
% baseName looks like: "subj_108_DAY_1..." so we take characters 8-17
subNum = baseName(8:17);

% Build a label for figure titles and output filenames
name = ['Saccadic Re-referencing and latency' subNum];
subNum = ['Sub ' baseName(8:11) ' Sess ' baseName(16:17) ' '];

% Trial range: we analyze every trial from 1 to the total
firsttrial = 1;
totaltrial = str2num(TrialNum(6:end));  % e.g., 'Trial80' → 80

% ---- FIXATION DURATION THRESHOLD ----
% A stable eye position must last at least this long to count as a "fixation".
% Default: 133 milliseconds (standard in oculomotor research).
durationtocallfixation = .133;  % seconds

% Convert that threshold from seconds into video frames
% (ifi = duration of one frame, e.g., 0.0167 sec for 60 Hz display)
framestocallfixation = round(durationtocallfixation / ifi);

% ---- SCREEN CENTER COORDINATES (in pixels) ----
Xcenter = wRect(3) / 2;  % horizontal center of the screen
Ycenter = wRect(4) / 2;  % vertical center of the screen

% Containers that will accumulate fixation coordinates across all trials
fixcounter = [];        % fixations that landed OUTSIDE the scotoma (green)
fixcounter_inside = []; % fixations that landed INSIDE the scotoma (red)

% Convert screen center to degrees of visual angle for axis limits on plots
xlimit = Xcenter / pix_deg;
ylimit = Ycenter / pix_deg_vert;

% ---- HEAT MAP GRID ----
% Create a grid (in degrees) that spans the visible screen area.
% Used to count how many fixations fell into each grid cell.
sampleX = (-xlimit:1:xlimit);
sampleY = (-ylimit:1:ylimit);
heatmatrix = zeros(length(sampleX), length(sampleY));

% ---- SCOTOMA (BLIND SPOT) GEOMETRY ----
% The scotoma is a circular region at the center of the screen.
% We create a binary image where 1 = inside scotoma, 0 = outside.
radius = scotomasize(1) / 2;  % radius of circular blind spot in pixels
[sx, sy] = meshgrid(-wRect(3)/2:wRect(3)/2, -wRect(4)/2:wRect(4)/2);
circlePixels = sx.^2 + sy.^2 <= radius.^2;  % 1 inside circle, 0 outside
newfig = circlePixels;
circlePixels = newfig;

% Tracks which trials had an inside vs. outside first fixation
arrayInside = [];   % list of trial numbers where fixation was inside scotoma

% ---- OPEN THE MAIN FIGURE (scatter plot of first fixations) ----
figure

% Per-trial counters: did the first fixation land inside or outside?
% NaN = trial had no valid data
counterInside = nan(totaltrial, 1);
counterOutside = nan(totaltrial, 1);

% ---- DRAW THE BACKGROUND OF THE SCATTER PLOT ----
% This draws the screen boundary, scotoma circle, crosshairs, and reference rings.
firstframetarget = [];

% White background rectangle (represents the full screen in degrees)
poss2 = [-(wRect(3)/2)/pix_deg -(wRect(4)/2)/pix_deg_vert ...
          ((wRect(3)/2)*2)/pix_deg ((wRect(4)/2)*2)/pix_deg_vert];
rectangle('Position', poss2, 'EdgeColor', [1 1 1], 'FaceColor', [1 1 1])
hold on
poss2 = poss2 * 1.2;  % slightly expand for visual padding

% Gray filled circle = scotoma area
poss = [-scotomadeg/2 -scotomadeg/2 scotomadeg scotomadeg];
rectangle('Position', poss, 'Curvature', [1 1], 'EdgeColor', [.8 .8 .8], 'FaceColor', [.8 .8 .8])
hold on

% Thin crosshair lines through the center
line([-15, 15], [0, 0], 'LineWidth', 1, 'Color', [.1 .1 .1])
hold on
line([0, 0], [-15, 15], 'LineWidth', 1, 'Color', [.1 .1 .1])
hold on

% Reference circles at 10° and 15° eccentricity
viscircles([0 0], 20/2, 'EdgeColor', [.1 .1 .1], 'DrawBackgroundCircle', false, 'LineWidth', 1);
viscircles([0 0], 30/2, 'EdgeColor', [.1 .1 .1], 'DrawBackgroundCircle', false, 'LineWidth', 1);
text(0, -11.5, '10^{\circ} ', 'FontSize', 20)
text(0, -6.5,  '5^{\circ} ',  'FontSize', 20)
text(0, -16.5, '15^{\circ} ', 'FontSize', 20)


%% ---- MAIN TRIAL LOOP ----
% For each trial, find the FIRST fixation after the target appeared and
% determine whether it landed inside or outside the scotoma.

for i = firsttrial:totaltrial
    TrialNum = strcat('Trial', num2str(i));  % e.g., 'Trial1', 'Trial2', ...

    % Safety check: make sure the last fixation has an end-frame recorded
    if exist('EyeSummary.(TrialNum).FixationIndices(end,2)') == 0
        EyeSummary.(TrialNum).FixationIndices(end,2) = length(EyeSummary.(TrialNum).EyeData);
    end;

    % Find which video frames occurred AFTER the target was shown on screen.
    % EyeData column 5 = timestamp; TimeStamps.Stimulus = when target appeared.
    FramesAfterTargetPresentation = find(EyeSummary.(TrialNum).EyeData(:,5) >= ...
                                         EyeSummary.(TrialNum).TimeStamps.Stimulus);

    % Only analyze this trial if we have eye data recorded after target onset
    if length(FramesAfterTargetPresentation) > 0

        skipp(i) = 1;  % flag: this trial had valid data

        % Record the very first frame after the target appeared
        firstframetarget = [firstframetarget FramesAfterTargetPresentation(1)];

        % ---- TARGET LOCATION ----
        % Convert target position from degrees to pixels
        Heatmap.(TrialNum).TargetX = EyeSummary.(TrialNum).TargetX * pix_deg;
        Heatmap.(TrialNum).TargetY = EyeSummary.(TrialNum).TargetY * pix_deg;

        tgt_y = Heatmap.(TrialNum).TargetY;
        tgt_x = Heatmap.(TrialNum).TargetX;

        % Absolute target position on screen (relative to top-left corner)
        Heatmap.(TrialNum).TargetXRespectToCenter = Xcenter + Heatmap.(TrialNum).TargetX;
        Heatmap.(TrialNum).TargetYRespectToCenter = Ycenter + Heatmap.(TrialNum).TargetY;

        fix = 0;
        cntr = 0;

        clear ww
        % Get all fixation periods that started AFTER the target appeared
        ww = EyeSummary.(TrialNum).FixationIndices( ...
             EyeSummary.(TrialNum).FixationIndices(:,1) > FramesAfterTargetPresentation(1), :);

        countr{i} = ww;
        clear w

        % ---- FIND THE FIRST VALID FIXATION ----
        % A fixation only counts if:
        %   1. It lasted long enough (>= framestocallfixation frames)
        %   2. It started at least 10 frames after target onset
        %      (to exclude fast reflexive blinks/noise right at stimulus onset)
        w = [];
        w2 = [];
        if isempty(ww) == 0
            for jid = 1:length(ww(:,1))
                if ww(jid,2) - ww(jid,1) >= framestocallfixation && ...
                   ww(jid,1) > FramesAfterTargetPresentation(1) + 10
                    w = ww(jid,1);   % start frame of this fixation
                    w2 = ww(jid,2);  % end frame of this fixation
                    break  % stop after finding the FIRST qualifying fixation
                end
            end
        end

        % Only continue if we found at least one valid fixation
        if isempty(w) == 0

            % Record the start/end frames and duration of this first fixation
            FirstFrameFix(i) = w;
            LastFrameFix(i) = w2;
            LengthFirstfixation(i) = w2 - w;

            % ---- REACTION TIME ----
            % How long from target appearance to the start of this fixation?
            RT_tgt = EyeSummary.(TrialNum).EyeData(FramesAfterTargetPresentation(1), 5);
            RT_fix = EyeSummary.(TrialNum).EyeData(w, 5);
            RT_first_saccade(i) = RT_fix - RT_tgt;  % reaction time in seconds

            % ---- EYE POSITION AT FIRST FIXATION ----
            EyeX = EyeSummary.(TrialNum).EyeData(w, 1);  % pixel x coordinate
            EyeY = EyeSummary.(TrialNum).EyeData(w, 2);  % pixel y coordinate

            % Where did the eye land relative to where the target was?
            % (positive diffx = eye was to the right of the target)
            diffx = EyeX - (wRect(3)/2 + tgt_x);
            diffy = EyeY - (wRect(4)/2 + tgt_y);

            % ---- CHECK IF FIXATION WAS INSIDE OR OUTSIDE THE SCOTOMA ----
            % First, confirm the eye position is within the screen boundaries
            if round(wRect(3)/2+diffx) <= wRect(3) && round(wRect(4)/2+diffy) <= wRect(4) && ...
               round(wRect(3)/2+diffx) > 0 && round(wRect(4)/2+diffy) > 0

                if circlePixels(round(wRect(4)/2+diffy), round(wRect(3)/2+diffx)) == 0
                    % ---- OUTSIDE SCOTOMA (successful trial) ----
                    % The eye landed where the target was visible → green dot
                    cntr = 1;
                    Heatmap.(TrialNum).OneFixationX(cntr) = EyeSummary.(TrialNum).EyeData(w, 1);
                    Heatmap.(TrialNum).OneFixationY(cntr) = EyeSummary.(TrialNum).EyeData(w, 2);
                    counterOutside(i) = 2;  % 2 = first fixation was outside
                    counterAll(i) = 2;

                elseif circlePixels(round(wRect(4)/2+diffy), round(wRect(3)/2+diffx)) == 1
                    % ---- INSIDE SCOTOMA (unsuccessful trial) ----
                    % The eye landed in the blind spot → red dot
                    insidecntr = 1;
                    counterAll(i) = 1;
                    counterInside(i) = 1;  % 1 = first fixation was inside
                    Heatmap.(TrialNum).OneFixationXinside(insidecntr) = EyeSummary.(TrialNum).EyeData(w, 1);
                    Heatmap.(TrialNum).OneFixationYinside(insidecntr) = EyeSummary.(TrialNum).EyeData(w, 2);
                end
            end

            % ---- PROCESS OUTSIDE FIXATIONS ----
            if isfield(Heatmap.(TrialNum), 'OneFixationX')
                % Remove any zero-padding artifacts
                Heatmap.(TrialNum).OneFixationXClean = ...
                    Heatmap.(TrialNum).OneFixationX(Heatmap.(TrialNum).OneFixationX ~= 0);
                Heatmap.(TrialNum).OneFixationYClean = ...
                    Heatmap.(TrialNum).OneFixationY(Heatmap.(TrialNum).OneFixationY ~= 0);

                % Record reaction time for this successful trial
                RT_first_saccadeout(i) = RT_first_saccade(i);

                % Convert eye position to be relative to the target location
                % (so the origin of all plots = where the target was)
                offsetTarget.(TrialNum).FixationY = ...
                    Heatmap.(TrialNum).OneFixationYClean - Heatmap.(TrialNum).TargetYRespectToCenter;
                offsetTarget.(TrialNum).FixationX = ...
                    Heatmap.(TrialNum).OneFixationXClean - Heatmap.(TrialNum).TargetXRespectToCenter;

                % Safety fix: X and Y arrays must have the same length
                if length(offsetTarget.(TrialNum).FixationY) ~= length(offsetTarget.(TrialNum).FixationX)
                    if length(offsetTarget.(TrialNum).FixationY) > length(offsetTarget.(TrialNum).FixationX)
                        offsetTarget.(TrialNum).FixationY = ...
                            offsetTarget.(TrialNum).FixationY(1:length(offsetTarget.(TrialNum).FixationX));
                    elseif length(offsetTarget.(TrialNum).FixationY) < length(offsetTarget.(TrialNum).FixationX)
                        offsetTarget.(TrialNum).FixationX = ...
                            offsetTarget.(TrialNum).FixationX(1:length(offsetTarget.(TrialNum).FixationY));
                    end
                end

                % Store final [X, Y] fixation coordinates relative to target center
                coordinates.(TrialNum).RelativeToCenter = ...
                    [offsetTarget.(TrialNum).FixationX'  offsetTarget.(TrialNum).FixationY'];

                % ---- PLOT THIS FIXATION AS A GREEN DOT ----
                scatter((coordinates.(TrialNum).RelativeToCenter(1,1)/pix_deg), ...
                        (coordinates.(TrialNum).RelativeToCenter(1,2))/pix_deg_vert, ...
                        30, [0 1 0], 'filled');
                hold on
                set(gca, 'YDir', 'reverse')  % flip Y so up = up on screen

                % Convert to degrees for the heat-map grid counter
                degX = coordinates.(TrialNum).RelativeToCenter(1,1) / pix_deg;
                degY = coordinates.(TrialNum).RelativeToCenter(1,2) / pix_deg_vert;

                % Increment the appropriate grid cell in the heat map
                for sss = 2:length(sampleX)
                    for dd = 2:length(sampleY)
                        if degX <= sampleX(sss) && degX >= sampleX(sss-1) && ...
                           degY <= sampleY(dd) && degY >= sampleY(dd-1)
                            heatmatrix(sss-1, dd-1) = heatmatrix(sss-1, dd-1) + 1;
                        end
                    end
                end

                % Add this trial's fixation to the running list of all outside fixations
                fixcount = coordinates.(TrialNum).RelativeToCenter(1,:);
                fixcounter = [fixcounter; fixcount];
                clear fixcount
                hold on
            end

            % ---- PROCESS INSIDE FIXATIONS ----
            if isfield(Heatmap.(TrialNum), 'OneFixationXinside')
                Heatmap.(TrialNum).OneFixationXCleaninside = ...
                    Heatmap.(TrialNum).OneFixationXinside(Heatmap.(TrialNum).OneFixationXinside ~= 0);
                Heatmap.(TrialNum).OneFixationYCleaninside = ...
                    Heatmap.(TrialNum).OneFixationYinside(Heatmap.(TrialNum).OneFixationYinside ~= 0);

                % Record reaction time for this failed trial
                RT_first_saccadein(i) = RT_first_saccade(i);

                % Convert to target-centered coordinates (same as for outside)
                offsetTarget.(TrialNum).FixationYinside = ...
                    Heatmap.(TrialNum).OneFixationYCleaninside - Heatmap.(TrialNum).TargetYRespectToCenter;
                offsetTarget.(TrialNum).FixationXinside = ...
                    Heatmap.(TrialNum).OneFixationXCleaninside - Heatmap.(TrialNum).TargetXRespectToCenter;

                coordinates.(TrialNum).RelativeToCenterinside = ...
                    [offsetTarget.(TrialNum).FixationXinside'  offsetTarget.(TrialNum).FixationYinside'];

                % ---- PLOT THIS FIXATION AS A RED DOT ----
                scatter((coordinates.(TrialNum).RelativeToCenterinside(1,1)/pix_deg), ...
                        (coordinates.(TrialNum).RelativeToCenterinside(1,2))/pix_deg_vert, ...
                        30, [1 0 0], 'filled');
                hold on
                set(gca, 'YDir', 'reverse')

                degXinside = coordinates.(TrialNum).RelativeToCenterinside(1,1) / pix_deg;
                degYinside = coordinates.(TrialNum).RelativeToCenterinside(1,2) / pix_deg_vert;
                arrayInside = [arrayInside i];  % remember which trial this was
            end

            % Add this inside fixation to the running list
            if isfield(Heatmap.(TrialNum), 'OneFixationXinside')
                ff2 = coordinates.(TrialNum).RelativeToCenterinside(1,:);
                fixcounter_inside = [fixcounter_inside; ff2];
                clear ff2
            end
            clear fixcount
            hold on
        end
    end
end


%% ---- COMPUTE SUMMARY STATISTICS ----

% Axis limits for all plots (in degrees, ±20% padding)
xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);

% Convert pixel fixation arrays to degrees of visual angle
if isempty(fixcounter) == 0
    FixationsX = fixcounter(:,1) / pix_deg;
    FixationsY = fixcounter(:,2) / pix_deg_vert;
    AllFix = [FixationsX FixationsY];  % combined outside fixation coordinates in degrees
end

FixationsXinside = fixcounter_inside(:,1) / pix_deg;
FixationsYinside = fixcounter_inside(:,2) / pix_deg_vert;
AllFixinside = [FixationsXinside FixationsYinside];  % inside fixation coordinates in degrees

hold on

% ---- AVERAGE REACTION TIMES ----
if isempty(fixcounter) == 0
    % Reaction time for OUTSIDE fixations (successful trials)
    RT_saccadeNonzout = RT_first_saccadeout(RT_first_saccadeout ~= 0);
    averageRTout = mean(RT_saccadeNonzout);
    txt32 = num2str(averageRTout);
    if length(txt32) == 3
        txt32 = txt32(1:3);
    elseif length(txt32) == 2
        txt32 = txt32(1:2);
    elseif length(txt32) == 4
        txt32 = txt32(1:4);
    else
        txt32 = txt32(1:5);
    end
end

% Reaction time for INSIDE fixations (failed trials)
RT_saccadeNonzin = RT_first_saccadein(RT_first_saccadein ~= 0);
averageRTin = mean(RT_saccadeNonzin);
txt22 = num2str(averageRTin);
if length(txt22) > 5
    txt22 = txt22(1:5);
end

% Overall average reaction time (all trials)
RT_saccadeNonz = RT_first_saccade(RT_first_saccade ~= 0);
averageRT = mean(RT_saccadeNonz);
txt12 = num2str(averageRT);
txt12 = txt12(1:5);

% ---- PERCENTAGE OF SUCCESSFUL TRIALS ----
% How often did the first fixation land outside the scotoma?
data = [];
if isempty(fixcounter) == 0
    FixationsX = fixcounter(:,1) / pix_deg;
    FixationsY = fixcounter(:,2) / pix_deg_vert;
    data = [FixationsX FixationsY];  % successful trials (outside scotoma)
end
data2 = [FixationsXinside FixationsYinside];  % failed trials (inside scotoma)

% percentage = fraction that were inside (then we subtract to get outside %)
percentage = size(data2,1) / (size(data2,1) + size(data,1)) * 100;
tuttefix = (size(data2,1) + size(data,1));  % total number of valid trials
percentage = 100 - percentage;  % now = % that were OUTSIDE (successful)

% Format for display on plot
txt11 = num2str(percentage);
if length(txt11) == 3
    txt11 = txt11(1:3);
elseif length(txt11) == 2
    txt11 = txt11(1:2);
else
    txt11 = txt11;
end


%% ---- FIGURE 1: Fixation Distribution (no BCEA yet) ----

set(gca, 'FontName', 'Arial')
set(gca, 'YDir', 'reverse')
set(gca, 'FontSize', 26)
title([subNum 'fixation distribution']);
ylabel('degrees of visual angle', 'fontsize', 28);
xlabel('degrees of visual angle', 'fontsize', 28);
pbaspect([1.5 1 1]);

hold on

xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);

% Combine all fixations (outside + inside) to compute the overall BCEA
data3 = [data; data2];
ellli = cov(data3(:,1), data3(:,2));  % covariance matrix of all landing positions

% Save the scatter plot (no BCEA overlay yet)
print([name '_fixationdistribution'], '-dpng', '-r300');


%% ---- COMPUTE BCEA (Bivariate Contour Ellipse Area) ----
% BCEA measures how spread out the first fixations are across trials.
% A smaller BCEA = more consistent, more targeted eye movements.
% The ellipse is drawn to enclose 68% of all fixation points (P=0.68).

checkBCEA = 0;
try
    % Draw the 68% confidence ellipse centered on the mean fixation location
    error_ellipse(ellli, mean(data3), .68)

    % Compute the area of that ellipse in degrees²
    [eigenvec, eigenval] = eig(ellli);
    d = sqrt(eigenval);
    areaEll = pi * d(1) * d(4);    % ellipse area formula: π × semi-axis1 × semi-axis2
    areaEllarcmin = 3600 * areaEll; % convert degrees² to arcminutes²
    caption = round(areaEllarcmin) / 3600;  % convert back to degrees² for display

    thetaM = rad2deg(acos(eigenvec(1,1)));  % rotation angle of the ellipse

    txt10 = num2str(caption);
    if caption > 10
        txt10 = txt10(1:5);
    else
        txt10 = txt10(1:4);
    end
    checkBCEA = 1;  % flag: BCEA was successfully computed
end
hold on


%% ---- FIGURE 1 (continued): Add statistics text ----

text(11, 11, [txt11, '% fixations'], 'FontSize', 20)
text(11, 13, ['outside scotoma'], 'FontSize', 20)
text(11, 15, ['RT in= ' txt22, ' s'], 'FontSize', 20)   % reaction time for failed trials
if isempty(fixcounter) == 0
    text(11, 17, ['RT out= ' txt32, ' s'], 'FontSize', 20) % reaction time for successful trials
end
text(11, 9, ['BCEA= ' txt10, ' deg^{' num2str(2) '}'], 'FontSize', 20)

% Save with BCEA and statistics
print([name '_fixationdistributionBCEA'], '-dpng', '-r300');


%% ---- FIGURE 2: Landing BCEA (all fixations in blue) ----

figure

% Redraw background (scotoma, crosshairs, reference rings)
rectangle('Position', poss2, 'EdgeColor', [1 1 1], 'FaceColor', [1 1 1])
hold on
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

% All fixations as blue dots (no inside/outside distinction)
scatter(data3(:,1), data3(:,2), 30, [0 0 1], 'filled');

set(gca, 'FontName', 'Arial')
set(gca, 'YDir', 'reverse')
set(gca, 'FontSize', 26)
title([subNum 'landing BCEA']);

if checkBCEA == 1
    text(11, 11, ['BCEA= ' txt10, ' deg^{' num2str(2) '}'], 'FontSize', 20)
end

ylabel('degrees of visual angle', 'fontsize', 28);
xlabel('degrees of visual angle', 'fontsize', 28);
xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);
pbaspect([1.5 1 1]);

print([name '_landingBCEA'], '-dpng', '-r300');


%% ---- FIGURE 3: Kernel Density Estimate (heat map) ----
% Instead of individual dots, this shows a smooth density map of where
% fixations were most concentrated.

figure
rectangle('Position', poss2, 'EdgeColor', [1 1 1], 'FaceColor', [1 1 1])
hold on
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

hold on

% Compute the KDE bandwidth from the spread of the data
dens = std(data3) / length(data3)^(1/10);
npern = 512;  % grid resolution (512×512 points)
MAX = max(data3,[],1); MIN = min(data3,[],1); Range = MAX - MIN;
MAX_XY = MAX + Range/4; MIN_XY = MIN - Range/4;

% Run the kernel density estimator
[bandwidth, density, X, Y] = kde2d_mm(data3, npern, MAX_XY, MIN_XY, dens);

% Draw the density as a contour map (50 contour levels)
contour3(X, Y, density, 50), hold on
view(2)  % view from directly above (2D top-down view)
pbaspect([1.5 1 1]);
set(gca, 'FontName', 'Arial')
set(gca, 'YDir', 'reverse')
set(gca, 'FontSize', 26)
title([subNum 'landing kernel']);
hold on
ylabel('degrees of visual angle', 'fontsize', 28);
xlabel('degrees of visual angle', 'fontsize', 28);
hold on

xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);

print([name 'landing_kernel'], '-dpng', '-r300');


%% ---- FIGURE 4 & 5: Outside-only and Inside-only plots ----

% Build arrays of which trials were inside vs. outside
outside_array = [(1:totaltrial)' counterOutside];
inside_array  = [(1:totaltrial)' counterInside];

trials_inside  = inside_array(inside_array(:,2) == 1);
trials_outside = outside_array(outside_array(:,2) == 2);


% ---- FIGURE 4: Outside only (green dots) ----
figure

rectangle('Position', poss2, 'EdgeColor', [1 1 1], 'FaceColor', [1 1 1])
hold on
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

if isempty(fixcounter) == 0
    scatter((fixcounter(:,1)/pix_deg), fixcounter(:,2)/pix_deg_vert, 30, [0 1 0], 'filled');
    hold on
end
set(gca, 'YDir', 'reverse')
ylabel('degrees of visual angle', 'fontsize', 28);
xlabel('degrees of visual angle', 'fontsize', 28);
xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);
set(gca, 'FontSize', 26)
title([subNum 'outside only']);
pbaspect([1.5 1 1]);

print([name 'outsideonly'], '-dpng', '-r300');


% ---- FIGURE 5: Inside only (red dots) ----
figure

rectangle('Position', poss2, 'EdgeColor', [1 1 1], 'FaceColor', [1 1 1])
hold on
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

scatter(fixcounter_inside(:,1)/pix_deg, fixcounter_inside(:,2)/pix_deg_vert, 30, [1 0 0], 'filled');
hold on
set(gca, 'YDir', 'reverse')

ylabel('degrees of visual angle', 'fontsize', 28);
xlabel('degrees of visual angle', 'fontsize', 28);
xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);
set(gca, 'FontSize', 26)
title([subNum 'inside only']);
pbaspect([1.5 1 1]);

print([name 'insideonly'], '-dpng', '-r300');

% Final table: which trial each inside fixation belonged to, and its coordinates
matrixinside = [arrayInside' fixcounter_inside];
