#!/bin/bash
# Question 2 step 5: /opt/course/2/pod1-status-command.sh contains 'kubectl'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb02 5
