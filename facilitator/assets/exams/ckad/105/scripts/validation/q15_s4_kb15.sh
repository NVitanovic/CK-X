#!/bin/bash
# Question 15 step 4: LimitRange max cpu = '40m'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step kb15 4
