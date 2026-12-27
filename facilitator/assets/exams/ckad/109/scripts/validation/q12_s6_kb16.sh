#!/bin/bash
# Question 12 step 6: logger-con command contains 'tail -f /var/log/cleaner/cleaner.log'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb16 6
