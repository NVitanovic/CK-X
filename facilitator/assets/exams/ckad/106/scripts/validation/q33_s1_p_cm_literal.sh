#!/bin/bash
# Question 33 step 1: configmap/app-cfg exists in namespace p-cm-literal
exec bash "$(dirname "$0")/../lib/ckx-run.sh" step p_cm_literal 1
