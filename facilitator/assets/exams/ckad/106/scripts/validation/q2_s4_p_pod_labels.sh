#!/bin/bash
# Question 2 step 4: label tier = 'frontend'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_labels 4
