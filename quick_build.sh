#!/bin/bash
(set -o pipefail; ./build.sh 2>&1 | less -XRF) && PATH=lib ./build/out/bin/reagence.exe