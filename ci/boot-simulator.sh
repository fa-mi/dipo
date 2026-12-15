#!/bin/bash
# Boots the test simulator and waits for the boot to finish, before any test
# starts. Usage: ci/boot-simulator.sh <udid>
#
# Left to `xcodebuild test`, the simulator boots straight after the build and
# the app is launched into it while the first boot is still under way. Under
# that load the test runner sometimes failed to connect ("The test runner hung
# before establishing connection"), and on the sdk-emulator runner a local
# request to the Firebase emulator took up to 55 s, so the first sign-in timed
# out. Here the build has finished and the boot runs alone, to the end.
#
# Waiting for the load average to fall was tried as well (#290) and dropped:
# on these 3-CPU runners it rose from about 175 to about 600 in the five
# minutes after the boot and never fell, so it only cost five minutes a job.
set -euo pipefail
udid="$1"
start=$(date +%s)

# -b boots the device if it isn't booted, and returns once the boot, data
# migration included, has finished. It reports progress every second or so;
# the whole report is printed only when the boot fails.
log=$(mktemp)
if ! xcrun simctl bootstatus "$udid" -b > "$log" 2>&1; then
  cat "$log"
  echo "::error::The simulator did not boot"
  exit 1
fi
echo "Simulator booted after $(( $(date +%s) - start ))s"
# Which data migrations the first boot ran, and how often each was seen.
grep -oE 'Running plugin [^ ]+' "$log" | sort | uniq -c | sort -rn | sed -n '1,8p' || true

# What the runner is busy with once the boot is done, for a run that still
# fails at launch: the load average and the processes using the most CPU,
# by executable name (-c).
echo "Load average: $(sysctl -n vm.loadavg)"
ps -Aco pcpu=,rss=,comm= -r | sed -n '1,12p'
