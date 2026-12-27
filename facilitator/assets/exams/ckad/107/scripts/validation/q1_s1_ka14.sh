#!/bin/bash
# Question 1 step 1: svc/jupiter-crew-svc exists in namespace jupiter
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step ka14 1
