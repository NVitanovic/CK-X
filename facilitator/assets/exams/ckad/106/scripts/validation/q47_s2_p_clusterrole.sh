#!/bin/bash
# Question 47 step 2: binding roleRef = 'p-clusterrole-node-viewer'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_clusterrole 2
