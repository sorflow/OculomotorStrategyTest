% =========================================================================
% FILE: Saccadic_precision_latency_percent_metrics.m
% =========================================================================
% PURPOSE:
%   Measures SACCADIC PRECISION — how accurately and consistently the eyes
%   land on or near the target once the participant has learned to use their
%   Preferred Retinal Locus (PRL).
%
%   Unlike the re-referencing script (which only looks at the very first
%   saccade), this script finds the FIRST fixation in each trial that
%   lands OUTSIDE the scotoma — meaning the target was finally visible.
%   That could be the 1st, 2nd, 3rd saccade, etc.
%
%   This script also counts how many trials were "useful" (i.e., the
%   participant eventually got the target outside the scotoma at all).
%
% KEY OUTPUTS (saved as PNG images):
%   *[name] BCEA.png              - Scatter of first-successful fixations + BCEA ellipse
%   *[name] BCEA_latency.png      - Same + reaction time annotation
%   *[name] BCEA_latency_useful.png - Same + percentage of useful trials
%
% KEY METRICS COMPUTED:
%   BCEA_in_deg   - Size of the BCEA ellipse in degrees² (smaller = more precise)
%   averageRTout  - Average time (sec) from target onset to first useful fixation
%   usefultrials  - Percentage of trials where the target was ever found
%
% WHAT THE COLORS MEAN:
%   GREEN dot = the first useful fixation was ALSO the first absolute fixation
%               of the trial (participant nailed it immediately)
%   RED dot   = the first useful fixation came AFTER one or more scotoma
%               fixations (participant had to search first)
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

%% ---- SETUP ----

% Add the Functions folder so MATLAB can find the helper functions
addpath([cd '/Functions']);

% Extract short participant ID from filename for plot titles
subN = baseName(8:17);
name = ['Saccadic Precision' subN];
subNum = ['Sub ' baseName(8:10) ' Sess ' baseName(16:17) ' '];

firsttrial = 1;
totaltrial = str2num(TrialNum(6:end));  % e.g., 'Trial80' → 80

% ---- FIXATION DURATION THRESHOLD ----
% Only count a stable eye position as a "fixation" if it lasted
% at least 133 ms (standard threshold in the literature).
durationtocallfixation = .133;  % seconds
framestocallfixation = round(durationtocallfixation / ifi);  % in video frames

% ---- SCREEN CENTER ----
Xcenter = wRect(3) / 2;
Ycenter = wRect(4) / 2;

xlimit = Xcenter / pix_deg;       % screen half-width in degrees
ylimit = Ycenter / pix_deg_vert;  % screen half-height in degrees
fixcounter = [];  % will collect [X, Y] coordinates of all valid fixations

% Heat-map grid (in degrees of visual angle)
sampleX = (-xlimit:1:xlimit);
sampleY = (-ylimit:1:ylimit);
heatmatrix = zeros(length(sampleX), length(sampleY));

% ---- SCOTOMA (BLIND SPOT) GEOMETRY ----
% Build a pixel-wise binary mask: 1 = inside scotoma, 0 = outside
radius = scotomasize(1) / 2;
[sx, sy] = meshgrid(-wRect(3)/2:wRect(3)/2, -wRect(4)/2:wRect(4)/2);
circlePixels = sx.^2 + sy.^2 <= radius.^2;
newfig = circlePixels;
circlePixels = newfig;

firstframetarget = [];

% greenDot(i) = 1  → trial i: the first OUTSIDE fixation was also the very
%                              first fixation of the trial (green dot)
% greenDot(i) = NaN → trial i: the participant needed extra saccades first (red dot)
greenDot = nan(totaltrial, 1);

% valid_trials(i) = 1 → trial i had at least one fixation outside scotoma
valid_trials = nan(totaltrial, 1);


%% ---- MAIN TRIAL LOOP ----
% For each trial, scan through all fixations to find the FIRST one that
% landed outside the scotoma (where the target would be visible).

for i = firsttrial:totaltrial
    TrialNum = strcat('Trial', num2str(i));

    % Safety check: ensure last fixation has a recorded end-frame
    if exist('EyeSummary.(TrialNum).FixationIndices(end,2)') == 0
        EyeSummary.(TrialNum).FixationIndices(end,2) = length(EyeSummary.(TrialNum).EyeData);
    end;

    % Find all frames after the target appeared on screen
    FramesAfterTargetPresentation = find(EyeSummary.(TrialNum).EyeData(:,5) >= ...
                                         EyeSummary.(TrialNum).TimeStamps.Stimulus);

    if length(FramesAfterTargetPresentation) > 0  % trial has valid post-stimulus data

        firstframetarget = [firstframetarget FramesAfterTargetPresentation(1)];
        skipp(i) = 1;

        % ---- TARGET LOCATION ----
        Heatmap.(TrialNum).TargetX = EyeSummary.(TrialNum).TargetX * pix_deg;
        Heatmap.(TrialNum).TargetY = EyeSummary.(TrialNum).TargetY * pix_deg;

        tgt_x = Heatmap.(TrialNum).TargetX;
        tgt_y = Heatmap.(TrialNum).TargetY;

        Heatmap.(TrialNum).TargetXRespectToCenter = Xcenter + Heatmap.(TrialNum).TargetX;
        Heatmap.(TrialNum).TargetYRespectToCenter = Ycenter + Heatmap.(TrialNum).TargetY;

        fix = 0;
        cntr = 0;
        counterr = 0;

        clear ww
        % Collect all fixation intervals that started after the target appeared
        ww = EyeSummary.(TrialNum).FixationIndices( ...
             EyeSummary.(TrialNum).FixationIndices(:,1) > FramesAfterTargetPresentation(1), :);

        ValidFixationsCounter{i} = ww;
        clear w
        clear w2

        w = [];
        w2 = [];

        % Keep only fixations that are long enough AND started 10+ frames
        % after stimulus onset (to avoid catching initial blink artifacts)
        if isempty(ww) == 0
            for jid = 1:length(ww(:,1))
                if ww(jid,2) - ww(jid,1) >= framestocallfixation && ...
                   ww(jid,1) > FramesAfterTargetPresentation(1) + 10
                    w  = [w  ww(jid,1)];   % start frames of all valid fixations
                    w2 = [w2 ww(jid,2)];   % end frames of all valid fixations
                end
            end
        end

        % Identify the very first valid fixation of this trial
        firstw = [];
        firstw2 = [];
        if isempty(ww) == 0
            for jiid = 1:length(ww(:,1))
                if ww(jiid,2) - ww(jiid,1) >= framestocallfixation && ...
                   ww(jiid,1) > FramesAfterTargetPresentation(1) + 10
                    firstw = ww(jiid,1);   % start of the absolute first fixation
                    firstw2 = ww(jiid,2);  % end of the absolute first fixation
                    break
                end
            end
        end

        % ---- SCAN THROUGH FIXATIONS TO FIND FIRST ONE OUTSIDE SCOTOMA ----
        if exist('w') == 1
            for ui = 1:length(w)

                % Timestamp when target appeared
                RT_tgt = EyeSummary.(TrialNum).EyeData(FramesAfterTargetPresentation(1), 5);

                % Eye position at the start of fixation ui
                target_x = EyeSummary.(TrialNum).EyeData(w(ui), 1);
                target_y = EyeSummary.(TrialNum).EyeData(w(ui), 2);

                % How far is the eye from where the target is on screen?
                diffx = target_x - (wRect(3)/2 + tgt_x);
                diffy = target_y - (wRect(4)/2 + tgt_y);

                counterr = 1;
                valid_trials(i) = 1;  % this trial had at least one fixation

                % Only process if eye is within screen boundaries
                if round(wRect(3)/2+diffx) <= wRect(3) && round(wRect(4)/2+diffy) <= wRect(4) && ...
                   round(wRect(3)/2+diffx) > 0 && round(wRect(4)/2+diffy) > 0

                    if circlePixels(round(wRect(4)/2+diffy), round(wRect(3)/2+diffx)) == 0 && ...
                       w(ui) > FramesAfterTargetPresentation(1)
                        % ---- THIS FIXATION IS OUTSIDE THE SCOTOMA ----
                        % The target is now visible to the participant.

                        cntr = 1;

                        % Measure reaction time from target onset to this fixation
                        RT_fix = EyeSummary.(TrialNum).EyeData(w(ui), 5);
                        RT_first_saccade(i) = RT_fix - RT_tgt;

                        % Record the eye position at this fixation
                        Heatmap.(TrialNum).OneFixationX(cntr) = EyeSummary.(TrialNum).EyeData(w(ui), 1);
                        Heatmap.(TrialNum).OneFixationY(cntr) = EyeSummary.(TrialNum).EyeData(w(ui), 2);

                        % Record which fixation number this was (1st, 2nd, 3rd...)
                        beginningFix = w(ui);
                        endFix = w2(ui);
                        LengthFirstfixation(i) = endFix - beginningFix;
                        whichfix(i) = ui;
                        totalnumberfix(i) = length(w);
                        firstfr(i) = firstw;

                        % Was this also the very first fixation of the trial?
                        if w(ui) == firstw
                            % Yes → participant nailed it on the first try → green dot
                            greenDot(i) = 1;
                        end

                        break  % stop looking; we found the first outside fixation
                    end
                end
            end

            % ---- COMPUTE TARGET-CENTERED COORDINATES ----
            if isfield(Heatmap.(TrialNum), 'OneFixationX')
                Heatmap.(TrialNum).OneFixationXClean = ...
                    Heatmap.(TrialNum).OneFixationX(Heatmap.(TrialNum).OneFixationX ~= 0);
                Heatmap.(TrialNum).OneFixationYClean = ...
                    Heatmap.(TrialNum).OneFixationY(Heatmap.(TrialNum).OneFixationY ~= 0);

                RT_first_saccadeout(i) = RT_first_saccade(i);

                % Subtract target position so all coordinates are relative to target
                offsetTarget.(TrialNum).FixationY = ...
                    Heatmap.(TrialNum).OneFixationYClean - Heatmap.(TrialNum).TargetYRespectToCenter;
                offsetTarget.(TrialNum).FixationX = ...
                    Heatmap.(TrialNum).OneFixationXClean - Heatmap.(TrialNum).TargetXRespectToCenter;

                % Safety: X and Y arrays must match in length
                if length(offsetTarget.(TrialNum).FixationY) ~= length(offsetTarget.(TrialNum).FixationX)
                    if length(offsetTarget.(TrialNum).FixationY) > length(offsetTarget.(TrialNum).FixationX)
                        offsetTarget.(TrialNum).FixationY = ...
                            offsetTarget.(TrialNum).FixationY(1:length(offsetTarget.(TrialNum).FixationX));
                    elseif length(offsetTarget.(TrialNum).FixationY) < length(offsetTarget.(TrialNum).FixationX)
                        offsetTarget.(TrialNum).FixationX = ...
                            offsetTarget.(TrialNum).FixationX(1:length(offsetTarget.(TrialNum).FixationY));
                    end
                end

                % Final coordinates: [X, Y] in pixels, relative to target center
                coordinates.(TrialNum).trgt = [offsetTarget.(TrialNum).FixationX'  offsetTarget.(TrialNum).FixationY'];
                coordinates.(TrialNum).FixAbs = [(Heatmap.(TrialNum).OneFixationX)'  (Heatmap.(TrialNum).OneFixationY)'];
                coordinates.(TrialNum).RelativeToCenter = coordinates.(TrialNum).trgt;

                % Convert first fixation to degrees for this trial
                degX = coordinates.(TrialNum).RelativeToCenter(1,1) / pix_deg;
                degY = coordinates.(TrialNum).RelativeToCenter(1,2) / pix_deg_vert;

                % Add to the running collection of all valid fixations
                fixcount = coordinates.(TrialNum).RelativeToCenter(1,:);
                fixcounter = [fixcounter; fixcount];
                clear fixcount
            end
        end

    else
        % No eye data after stimulus onset for this trial → skip it
        skipp(i) = 0;
    end
end


%% ---- PLOTTING ----

figure

% Draw background: screen boundary, scotoma, crosshairs, reference rings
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

hold on

% ---- DRAW EACH TRIAL'S FIXATION AS A DOT ----
all_valid_trials = [];
for i = firsttrial:totaltrial
    TrialNum = strcat('Trial', num2str(i));
    if skipp(i) == 1
        if isfield(Heatmap.(TrialNum), 'OneFixationX')
            if isnan(greenDot(i))
                % This trial required more than one saccade → red dot
                all_valid_trials = [all_valid_trials i];
                scatter((coordinates.(TrialNum).RelativeToCenter(1,1)/pix_deg), ...
                        (coordinates.(TrialNum).RelativeToCenter(1,2))/pix_deg_vert, ...
                        30, [1 0 0], 'filled');
            elseif greenDot(i) == 1
                % First saccade went straight to target → green dot
                all_valid_trials = [all_valid_trials i];
                scatter((coordinates.(TrialNum).RelativeToCenter(1,1)/pix_deg), ...
                        (coordinates.(TrialNum).RelativeToCenter(1,2))/pix_deg_vert, ...
                        30, [0 1 0], 'filled');
            end
        end
        hold on
    end
end
set(gca, 'YDir', 'reverse')

xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);

% ---- COLLECT ALL VALID FIXATIONS IN DEGREES ----
if ~isempty(fixcounter)
    FixationsX = fixcounter(:,1) / pix_deg;
    FixationsY = fixcounter(:,2) / pix_deg_vert;
    AllFix = [FixationsX FixationsY];
end

hold on

% ---- DETERMINE WHICH TRIALS NEVER FOUND THE TARGET ----
trials_out = all_valid_trials';          % trials where target was found
cnt = 1:totaltrial;
cnt2 = ismember(valid_trials, cnt);
all_trials = cnt(cnt2);                  % all trials with at least one fixation
pointers = ~ismember(all_trials, all_valid_trials);
trials_inside = all_trials(pointers);    % trials where target was never found

% Percentage of trials where the participant eventually got the target
usefultrials = (length(trials_out) / length(all_trials)) * 100;


% ---- COMPUTE REACTION TIME ----
if ~isempty(fixcounter)
    RT_saccadeNonzout = RT_first_saccadeout(RT_first_saccadeout ~= 0);
    averageRTout = mean(RT_saccadeNonzout);
    txt32 = num2str(averageRTout);
    if length(txt32) > 4
        txt32 = txt32(1:5);
    end

    FixationsX = fixcounter(:,1) / pix_deg;
    FixationsY = fixcounter(:,2) / pix_deg_vert;
    data = [FixationsX FixationsY];
end

set(gca, 'YDir', 'reverse')
title_two = ['Saccadic Precision ' name(end-8:end)];
set(gca, 'FontSize', 26)
title(title_two)
ylabel('degrees of visual angle', 'fontsize', 26);
xlabel('degrees of visual angle', 'fontsize', 26);
pbaspect([1.5 1 1]);

xlim([(-(wRect(3)/2)/pix_deg)*1.2   ((wRect(3)/2)/pix_deg)*1.2]);
ylim([(-(wRect(4)/2)/pix_deg_vert)*1.2  ((wRect(4)/2)/pix_deg_vert)*1.2]);


%% ---- COMPUTE AND DRAW THE BCEA ----
% BCEA = Bivariate Contour Ellipse Area — measures how clustered the
% fixation landing locations are around the target.
% P=0.68 means the ellipse encloses 68% of all fixation points.
% A smaller BCEA = the participant's saccades are landing more consistently
% in the same region (better adapted PRL).

if ~isempty(fixcounter)
    ellli = cov(FixationsX, FixationsY);  % 2×2 covariance matrix
    data = [FixationsX FixationsY];
    try
        % Draw the 68% confidence ellipse
        error_ellipse(ellli, mean(data), .68)

        % Compute ellipse area in degrees²
        [eigenvec, eigenval] = eig(ellli);
        d = sqrt(eigenval);
        BCEA_in_deg = pi * d(1) * d(4);   % area = π × semi-axis1 × semi-axis2

        thetaM = rad2deg(acos(eigenvec(1,1)));  % orientation of the ellipse

        txt10 = num2str(BCEA_in_deg);
        if BCEA_in_deg > 10
            txt10 = txt10(1:5);
        else
            txt10 = txt10(1:4);
        end
    end
end

% Save plot with just the BCEA ellipse (no text annotations yet)
print([name ' BCEA'], '-dpng', '-r300');


%% ---- ADD TEXT ANNOTATIONS ----

if ~isempty(fixcounter)
    % Display BCEA value and reaction time on the figure
    text(-6, 11, ['BCEA= ' txt10, ' deg^{' num2str(2) '}'], 'FontSize', 20)
    text(-6, 13, ['Saccade Latency= ' txt32, ' sec'], 'FontSize', 20)
end

% Save with BCEA + latency labels
print([name ' BCEA_latency'], '-dpng', '-r300');

% Compute and display percentage of useful (target-found) trials
usefultrials = (length(trials_out) / length(all_trials)) * 100;
txt312 = num2str(usefultrials);
text(-6, 15, ['Useful trials= ' txt312, '%'], 'FontSize', 20)

% Save final version with all three metrics shown
print([name ' BCEA_latency_useful'], '-dpng', '-r300');
