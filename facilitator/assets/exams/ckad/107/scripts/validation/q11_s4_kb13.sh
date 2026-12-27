#!/bin/bash
# Question 11 step 4: egress allowed to Pods with id=api
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb13 4
