#!/bin/sh
# Regenerates the app's demo data from the mod's hooks/demo.ts, so both show the same made-up sessions.
set -e
cd "$(dirname "$0")/../.."
node --input-type=module -e "import('./hooks/demo.ts').then(m => process.stdout.write(JSON.stringify({ snapshot: m.DEMO_SNAPSHOT }, null, 1) + '\n'))" > macos/MachineLoad/demo.json
