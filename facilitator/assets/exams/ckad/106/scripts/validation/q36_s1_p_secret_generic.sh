#!/bin/bash
# Question 36 step 1: secret/db-creds exists in namespace p-secret-generic
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_secret_generic 1
