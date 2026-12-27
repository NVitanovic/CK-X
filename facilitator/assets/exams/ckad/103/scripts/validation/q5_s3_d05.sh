#!/bin/bash
# Question 5 step 3: secret/mysecret exists in namespace drill-sec
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d05 3
