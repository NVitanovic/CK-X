#!/bin/bash
# Question 11 step 1: pod/webserver-sat-003 exists in namespace neptune
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka07 1
