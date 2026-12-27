#!/bin/bash
# Question 22 step 1: hpa/scaler exists in namespace p-dep-hpa
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_dep_hpa 1
