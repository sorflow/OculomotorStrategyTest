% =========================================================================
% FILE: Functions/GaussianMixtureLearning.m
% =========================================================================
% PURPOSE:
%   Implements the Expectation-Maximization (EM) algorithm to fit a
%   Gaussian Mixture Model (GMM) to 2D data.
%
%   In plain English: given a cloud of 2D points (e.g., eye positions),
%   this algorithm tries to find k "clusters" that best explain the data.
%   Each cluster is modeled as a 2D Gaussian (bell curve). The EM algorithm
%   alternates between:
%     E-Step: ask "given our current clusters, which cluster does each
%             point most likely belong to?"
%     M-Step: ask "given those assignments, what are the best new cluster
%             parameters (means, covariances)?"
%   It repeats until the assignments stop changing meaningfully.
%
% NOTE: This function is NOT called by the three main metric scripts.
%   It is part of a separate clustering toolkit included for research use.
%   See script_EM_plot.m for an example of how to use it.
%
% INPUTS:
%   x           - Nx2 array of 2D data points
%   means       - initial cluster center guesses (k × 2 matrix)
%   converiances- initial covariance matrices (one per cluster)
%   k           - number of Gaussian clusters to fit
%   r           - iteration counter (for display purposes)
%
% OUTPUTS:
%   new_means       - final cluster center positions
%   new_converiances- final cluster covariance matrices
%   new_P           - responsibility matrix (how much each cluster "owns" each point)
%   log_p_self      - log-likelihood values across iterations (tracks convergence)
%   liklihood       - final mixing proportions (how large each cluster is)
% =========================================================================
function   [new_means,new_converiances,new_P,log_p_self,liklihood] = GaussianMixtureLearning(x,means,converiances,k,r)
keepLooping = true;
MaxIteration = 100;
logliklihoodThreshold = 10e-9;
logliklihoodThresNew = 0;
logliklihoodThresOld = 0;
count = 0;
liklihood(1:k)=1/k;
log_p_self=[];

%%
    log_p= ComputeLogLiklihood(x,means,converiances,liklihood);
    logliklihoodThresNew = log_p;
    log_p_self=[log_p_self log_p];

%%
converiancess = converiances;
meanss = means;
while keepLooping
    display('Keep looping');
    r
    count = count+1;
    i=count
     logliklihoodThresOld = logliklihoodThresNew;
    
    P = E_Step(x,liklihood,meanss,converiancess);
    
    
    
    meanss_1=meanss;
    [meanss,converiancess,liklihood,log_p]=M_Step(P,x,meanss_1);
   
    logliklihoodThresNew = log_p;
    log_p_self=[log_p_self log_p];
    val = abs((logliklihoodThresNew - logliklihoodThresOld)/logliklihoodThresOld);
    if(count >= MaxIteration || val<logliklihoodThreshold)
        keepLooping = false;
    end
  
end
new_means = meanss;
new_converiances = {converiances,converiancess};
new_P = P;
end