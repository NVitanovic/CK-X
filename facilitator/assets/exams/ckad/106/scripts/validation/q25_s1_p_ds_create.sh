#!/bin/bash
# Question 25 step 1: daemonset/logger exists in namespace p-ds-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_ds_create 1
