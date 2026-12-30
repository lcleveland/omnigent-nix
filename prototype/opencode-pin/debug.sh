#!/usr/bin/env bash
# PROTOTYPE: start omnigent in the namespace and show why it is (not) healthy.
omni --debug start 2>&1 | tail -5
sleep 3
curl -s -m 3 http://127.0.0.1:6767/health; echo
cat "$HOME/.omnigent/plane-pair.json" 2>&1 | head -c 1500; echo
ls "$HOME/.omnigent"
