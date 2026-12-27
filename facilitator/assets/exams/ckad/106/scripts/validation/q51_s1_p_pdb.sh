#!/bin/bash
# Question 51 step 1: pdb/web-pdb exists in namespace p-pdb
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_pdb 1
