#!/bin/bash
# Question 47 step 1: serviceaccount/viewer exists in namespace p-clusterrole
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_clusterrole 1
