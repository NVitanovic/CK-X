#!/bin/bash
# Question 15 step 1: deploy/ckad00017-deployment exists in namespace ckad00017
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q23 1
