#!/bin/bash
# Question 2 step 2: image = 'nginx:alpine'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_labels 2
