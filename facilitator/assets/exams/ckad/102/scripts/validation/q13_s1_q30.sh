#!/bin/bash
# Question 13 step 1: pod/ckad00018-newpod exists in namespace ckad00018
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q30 1
