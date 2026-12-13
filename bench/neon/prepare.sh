#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p assets debug
java -Djava.awt.headless=true Surfaces.java
node street.mjs
