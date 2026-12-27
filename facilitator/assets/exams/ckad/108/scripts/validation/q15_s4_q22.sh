#!/bin/bash
# Question 15 step 4: /home/candidate/prompt/escargot/buffalo-deployment.yaml contains 'serviceAccountName: kangaroo'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step q22 4
