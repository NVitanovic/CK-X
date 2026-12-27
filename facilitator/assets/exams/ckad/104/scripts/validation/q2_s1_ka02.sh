#!/bin/bash
# Question 2 step 1: deploy/neptune-10ab exists in namespace neptune
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka02 1
