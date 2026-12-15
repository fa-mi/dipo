#!/bin/bash
# Boots the test simulator and waits until the runner is quiet, before any
# test starts. Usage: ci/boot-simulator.sh <udid> [max seconds to wait, 300]
#
# Left to `xcodebuild test`, the simulator boots straight after the build and
# the app is launched into it while the first boot's own work (data migration,
# daemons starting) still has the runner's CPU. Under that load the test runner
# sometimes failed to connect ("The test runner hung before establishing
# connection"), and on the sdk-emulator runner a local request to the Firebase
# emulator took up to 55 s, so the first sign-in timed out. Here the build has
# finished, the boot runs alone, and the tests wait for it to be done.
set -euo pipefail
udid="$1"
max_wait="${2:-300}"
start=$(date +%s)

# -b boots the device if it isn't booted, and returns once the boot, data
# migration included, has finished.
xcrun simctl bootstatus "$udid" -b
echo "Simulator booted after $(( $(date +%s) - start ))s"

# Then until the 1-minute load average is below the CPU count: the boot's
# after-work has settled and nothing else is holding the runner. Past
# max_wait, test anyway and say so; the tests decide, not this.
ncpu=$(sysctl -n hw.ncpu)
while :; do
  load=$(sysctl -n vm.loadavg | awk '{print $2}')
  waited=$(( $(date +%s) - start ))
  if awk -v l="$load" -v n="$ncpu" 'BEGIN { exit !(l < n) }'; then
    echo "Load $load on $ncpu CPUs after ${waited}s: ready"
    exit 0
  fi
  if [ "$waited" -ge "$max_wait" ]; then
    echo "::warning::Load is still $load on $ncpu CPUs after ${waited}s; testing anyway"
    exit 0
  fi
  echo "Load $load on $ncpu CPUs after ${waited}s; waiting"
  sleep 10
done
