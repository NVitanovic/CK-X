#!/bin/bash
# Question 7 step 5: label app (untouched) = 'shop'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_label_edit 5
