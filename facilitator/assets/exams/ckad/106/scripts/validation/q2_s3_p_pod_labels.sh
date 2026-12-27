#!/bin/bash
# Question 2 step 3: label app = 'web'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_labels 3
