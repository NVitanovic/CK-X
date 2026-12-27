#!/bin/bash
# Question 17 step 2: no other Pod got the protected label
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb03 2
