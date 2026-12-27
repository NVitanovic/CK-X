#!/bin/bash
# Question 15 step 1: node ckad-exam-worker label nodeName = 'nginxnode'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d15 1
