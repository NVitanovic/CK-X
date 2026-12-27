#!/bin/bash
# Question 17 step 2: change-cause = 'upgrade to 1.25'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_image 2
