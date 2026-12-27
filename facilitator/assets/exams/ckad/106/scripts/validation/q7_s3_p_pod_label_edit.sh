#!/bin/bash
# Question 7 step 3: label tier = 'frontend'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_label_edit 3
