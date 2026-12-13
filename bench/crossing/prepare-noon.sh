#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p debug assets
javac -d debug ../neon/Surfaces.java Crossing.java noon/Type.java
# The shared project manifest also loads the six generated textures of the benchmark.
for base in wet fascia shops mist stone alloy; do
    if [[ ! -s "assets/$base.png" ]]; then
        java -Djava.awt.headless=true -cp debug Crossing
        break
    fi
done
java -Djava.awt.headless=true -cp debug Type
exec "${BLENDER:-blender}" -b --factory-startup -t 6 --python-exit-code 1 -P noon/bake.py
