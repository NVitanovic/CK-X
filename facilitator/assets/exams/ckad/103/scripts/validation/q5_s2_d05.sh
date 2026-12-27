#!/bin/bash
# Question 5 step 2: /opt/drills/d05/admin-sa.yaml contains 'kind: ServiceAccount'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step d05 2
