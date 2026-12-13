#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p debug assets
javac -d debug ../neon/Surfaces.java Crossing.java
java -cp debug -Djava.awt.headless=true Crossing
node city.mjs
node alley.mjs
