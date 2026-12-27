#!/bin/bash
# Question 25 step 3: command/args contains 'sleep 3600'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_ds_create 3
