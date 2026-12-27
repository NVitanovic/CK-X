#!/bin/bash
# Question 2 step 1: secret/another-secret exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q02 1
