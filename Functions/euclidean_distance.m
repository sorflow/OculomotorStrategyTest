% =========================================================================
% FILE: Functions/euclidean_distance.m
% =========================================================================
% PURPOSE:
%   Computes the straight-line distance between two 2D points.
%   Used by the k-means clustering algorithm (KMEANS_Part1.m) to assign
%   each data point to its nearest cluster center.
%
% INPUTS:
%   x1 - [x, y] coordinates of point 1
%   x2 - [x, y] coordinates of point 2
%
% OUTPUT:
%   d - distance between the two points (same units as the input)
%
% FORMULA: d = sqrt( (x1-x2)^2 + (y1-y2)^2 )
%   This is the standard Pythagorean formula for distance in 2D.
% =========================================================================
function d = euclidean_distance(x1,x2)
	d = ((x1(1)-x2(1))^2 + (x1(2)-x2(2))^2)^0.5;
end
