#!/bin/bash
# Question 4 step 1: deploy/web-green exists in namespace venus
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka04 1
