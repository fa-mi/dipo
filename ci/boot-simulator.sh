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
# migration included, has finished.
xcrun simctl bootstatus "$udid" -b
echo "Simulator booted after $(( $(date +%s) - start ))s"

# What the runner is busy with once the boot is done, for a run that still
# fails at launch: the load average and the processes using the most CPU.
echo "Load average: $(sysctl -n vm.loadavg)"
ps -Ao pcpu=,rss=,comm= -r | head -12 || true
