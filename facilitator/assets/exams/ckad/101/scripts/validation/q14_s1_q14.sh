#!/bin/bash
# Question 14 step 1: /opt/KDPD00301/periodic.yaml contains 'kind: CronJob'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q14 1
