#!/bin/bash
# Question 17 step 6: t2/prod renders = 'web-canary 2 web-current 8'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb17 6
