#!/bin/bash
# Question 17 step 5: pod/secret-handler exists in namespace willow
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb14 5
