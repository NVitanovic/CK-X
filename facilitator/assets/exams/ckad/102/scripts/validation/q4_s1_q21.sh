#!/bin/bash
# Question 4 step 1: deploy/app-1 exists in namespace frontend
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q21 1
