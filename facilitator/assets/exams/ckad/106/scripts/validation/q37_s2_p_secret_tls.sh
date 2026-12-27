#!/bin/bash
# Question 37 step 2: type = 'kubernetes.io/tls'
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_secret_tls 2
