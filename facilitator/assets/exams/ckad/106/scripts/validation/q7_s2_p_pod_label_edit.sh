#!/bin/bash
# Question 7 step 2: label env = 'prod'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_label_edit 2
