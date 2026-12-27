#!/bin/bash
# Question 37 step 1: secret/web-tls exists in namespace p-secret-tls
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_secret_tls 1
