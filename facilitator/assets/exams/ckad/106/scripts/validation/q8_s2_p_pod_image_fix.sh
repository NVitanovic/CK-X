#!/bin/bash
# Question 8 step 2: image = 'nginx:1.25'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pod_image_fix 2
