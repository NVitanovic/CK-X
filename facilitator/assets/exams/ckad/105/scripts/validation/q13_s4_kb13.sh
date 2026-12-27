#!/bin/bash
# Question 13 step 4: egress allowed to Pods with id=api
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb13 4
