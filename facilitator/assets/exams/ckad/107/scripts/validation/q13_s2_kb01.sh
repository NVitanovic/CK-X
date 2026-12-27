#!/bin/bash
# Question 13 step 2: purpose=expired ConfigMaps left = '0'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb01 2
