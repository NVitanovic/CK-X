#!/bin/bash
# Question 13 step 2: pod/hello exists in namespace drill-adhoc (+2 more)
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d13 2
