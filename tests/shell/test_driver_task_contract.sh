#!/bin/sh
#
# Filename     : test_driver_task_contract.sh
# Description  : the shipped SYSTEM task bootstrap matches linbo_driverpostsync
# Assisted by  : Claude
# Date         : 20261202
#
# Install-LinboDriverTask.ps1 runs once in the golden image and registers the
# SYSTEM startup task. linbo_driverpostsync only looks at the result offline:
# the task file, the marker and its exact text, and it writes the batch the
# task runs. A mismatch in any of them is silent on the client (the RunOnce
# fallback takes over), so both sides are compared here.

PS1="$(dirname "$0")/../../src/serverfs/srv/linbo/linuxmuster-win/Install-LinboDriverTask.ps1"
DRIVERPOSTSYNC="$(dirname "$0")/../../src/linbofs/usr/bin/linbo_driverpostsync"

test_bootstrap_is_shipped_in_windows_folder() {
  assertTrue '[ -s "$PS1" ]'
}

test_task_name_matches() {
  name="$(sed -n "s/^\$TaskName = '\([^']*\)'.*/\1/p" "$PS1")"
  assertNotNull 'task name not found in bootstrap' "$name"
  assertTrue "linbo_driverpostsync does not look for task $name" \
    "grep -q 'System32/Tasks/$name\"' '$DRIVERPOSTSYNC'"
}

test_marker_path_matches() {
  root="$(sed -n "s/^\$InstallRoot = Join-Path \$env:ProgramData '\([^']*\)'.*/\1/p" "$PS1" | tr '\\' '/')"
  file="$(sed -n "s/^\$ReadyMarkerPath = Join-Path \$InstallRoot '\([^']*\)'.*/\1/p" "$PS1")"
  assertNotNull 'marker path not found in bootstrap' "$root$file"
  assertTrue "linbo_driverpostsync does not look for $root/$file" \
    "grep -q 'PROGRAMDATA_DIR/$root/$file\"' '$DRIVERPOSTSYNC'"
}

test_marker_text_matches() {
  written="$(sed -n "s/^ *-Value '\(LINBO SYSTEM[^']*\)'.*/\1/p" "$PS1")"
  expected="$(sed -n 's/.* = "\(LINBO SYSTEM[^"]*\)" \].*/\1/p' "$DRIVERPOSTSYNC")"
  assertNotNull 'marker text not found in bootstrap' "$written"
  assertEquals "$expected" "$written"
}

# linbo_driverpostsync compares the marker byte for byte: a BOM, as UTF8 adds
# in Windows PowerShell 5.1, would make it fail
test_marker_is_written_as_ascii() {
  assertTrue "grep -A3 -- '-LiteralPath \$ReadyMarkerPath' '$PS1' | grep -q -- '-Encoding ASCII'"
}

test_batch_path_matches() {
  batch="$(sed -n "s/^\$batchPath = 'C:\\\\\(.*\)'.*/\1/p" "$PS1" | tr '\\' '/')"
  assertEquals 'Drivers/LINBO/pnputil-install.cmd' "$batch"
  assertTrue 'linbo_driverpostsync stages elsewhere' \
    "grep -q 'DRIVERPOSTSYNC_TARGET=\"\$DRIVERPOSTSYNC_WINDOWS_ROOT/Drivers/LINBO\"' '$DRIVERPOSTSYNC'"
  assertTrue 'linbo_driverpostsync writes another batch' \
    "grep -q 'DRIVERPOSTSYNC_BATCH_FILE=\"\$DRIVERPOSTSYNC_TARGET/pnputil-install.cmd\"' '$DRIVERPOSTSYNC'"
}

. "$(dirname "$0")/shunit2"
