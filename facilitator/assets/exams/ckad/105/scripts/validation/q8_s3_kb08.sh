#!/bin/bash
# Question 8 step 3: deploy/aspen-api has all replicas ready
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb08 3
