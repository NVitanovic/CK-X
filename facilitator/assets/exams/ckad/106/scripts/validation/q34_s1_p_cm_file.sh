#!/bin/bash
# Question 34 step 1: configmap/file-cfg exists in namespace p-cm-file
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_cm_file 1
