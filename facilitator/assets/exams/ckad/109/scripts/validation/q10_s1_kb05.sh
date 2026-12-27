#!/bin/bash
# Question 10 step 1: cronjob/aspen-beat exists in namespace aspen
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb05 1
