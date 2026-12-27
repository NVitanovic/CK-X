#!/bin/bash
# Question 21 step 1: serviceaccount/deployer exists in namespace p-dep-sa
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_sa 1
