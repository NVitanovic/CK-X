#!/bin/bash
# Question 6 step 2: purpose=expired ConfigMaps left = '0'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb01 2
