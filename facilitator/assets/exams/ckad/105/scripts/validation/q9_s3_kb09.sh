#!/bin/bash
# Question 9 step 3: Service manager-api-svc selects the Pods of manager-api-deployment
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb09 3
