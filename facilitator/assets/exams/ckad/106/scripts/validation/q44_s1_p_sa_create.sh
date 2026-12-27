#!/bin/bash
# Question 44 step 1: serviceaccount/build-bot exists in namespace p-sa-create
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_sa_create 1
