% =========================================================================
% FILE: Functions/KMEANS_Part1.m
% =========================================================================
% PURPOSE:
%   Implements k-means clustering on 2D data.
%
%   K-means is a simple algorithm that divides data into k groups ("clusters").
%   It works by:
%     1. Start with k randomly chosen center points ("centroids")
%     2. Assign every data point to its nearest centroid
%     3. Move each centroid to the average location of all points assigned to it
%     4. Repeat steps 2-3 until assignments stop changing
%
%   In the context of this toolkit, k-means can be used to identify
%   clusters of fixation locations (e.g., to detect whether a participant
%   has formed a consistent PRL).
%
% NOTE: This function is NOT called by the three main metric scripts.
%   It is a standalone utility. See script_KMEANS.m and script.m for examples.
%
% INPUTS:
%   x               - Nx2 array of 2D data points
%   intialCentroid_idx - indices (row numbers) of the starting centroids
%   r               - current iteration number (for display)
%
% OUTPUTS:
%   membership - vector of length N: which cluster (1..k) each point belongs to
%   centroids  - final cluster center positions (k × 2 matrix)
%   count      - number of iterations the algorithm ran
%   sse_self   - Sum of Squared Errors at each iteration (measures how tight clusters are)
%
%r: number number of iterations...
%k: number of clusters...
%x: data input

%return membership array
function [membership,centroids,count,sse_self] = KMEANS_Part1(x,intialCentroid_idx,r)
	sizeX = size(x,1);
	numOfClunters = size(intialCentroid_idx,2);
	count = 0;
	centroids = x(intialCentroid_idx,:);
	sse_self = [];
    
	membership0 = returnMemberShip(x,centroids);
    %doPlot(x,membership0,r);
    keepLooping = true;
	while keepLooping
		count=count+1;
        r
        i=count
        disp('----');
        sse = computeSSE(x,centroids);
        sse_self = [sse_self,sse];
		centroids = update_centeroids(x,membership0);
		membership = returnMemberShip(x,centroids);
        %doPlot(x,membership,r);
		if(isequal(membership0,membership))
			keepLooping = false;
        end
		membership0 =  membership;
    end
	%doPlot(x,membership,centroids,r,count);
end 