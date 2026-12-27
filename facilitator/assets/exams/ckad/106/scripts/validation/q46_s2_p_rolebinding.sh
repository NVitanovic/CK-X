#!/bin/bash
# Question 46 step 2: roleRef = 'pod-reader'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_rolebinding 2
