#!/bin/bash
# Question 7 step 6: annotation owner = 'team-a'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_label_edit 6
