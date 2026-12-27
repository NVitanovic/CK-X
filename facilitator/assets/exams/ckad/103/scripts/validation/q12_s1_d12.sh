#!/bin/bash
# Question 12 step 1: pod/redis-storage exists in namespace drill-vol
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d12 1
