#!/bin/bash
# Question 17 step 1: all worker/runner Pods labelled and annotated
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb03 1
