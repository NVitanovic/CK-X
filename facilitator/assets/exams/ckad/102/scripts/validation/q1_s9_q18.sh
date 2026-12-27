#!/bin/bash
# Question 1 step 9: a Pod with label app=my-storage-app exists in namespace default
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q18 9
