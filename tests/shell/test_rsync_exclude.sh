#!/bin/sh
#
# Filename     : test_rsync_exclude.sh
# Description  : tests for the driver staging entry in rsync.exclude
# Assisted by  : Claude
# Date         : 20261202
#
# linbo_driverpostsync stages the Windows drivers of a client in
# C:\Drivers\LINBO. The folder must not end up in an image, but C:\Drivers
# must stay (the SYSTEM startup task checks its ACL), and so must the task's
# runner and marker in C:\ProgramData\LINBO\Drivers.
#
# The file is used in two ways: prepare_fs() in linbo_create_image removes
# the patterns as globs relative to the partition root, and linbo_sync /
# linbo_create_image pass it to rsync --exclude-from. Both are tested here.
# prepare_fs() is extracted with the path of the exclude file replaced, and
# print_efipart is stubbed out, so only its exclude loop runs.

SCRIPT="$(dirname "$0")/../../src/linbofs/usr/bin/linbo_create_image"
RSYNC_EXCLUDE="$(cd "$(dirname "$0")/../../src/linbofs/etc" && pwd)/rsync.exclude"

oneTimeSetUp() {
  . "$(dirname "$0")/lib/extract_function.sh"
  extract_function "$SCRIPT" prepare_fs \
    | sed "s|/etc/rsync.exclude|$RSYNC_EXCLUDE|" \
    > "$SHUNIT_TMPDIR/linbo_create_image_functions.sh"
  . "$SHUNIT_TMPDIR/linbo_create_image_functions.sh"
}

setUp() {
  TREE="$SHUNIT_TMPDIR/tree"
  rm -rf "$TREE" "$SHUNIT_TMPDIR/image" "$SHUNIT_TMPDIR/client"
}

print_efipart() {
  :
}

# make_windows_tree dir: a Windows partition after a driver run
make_windows_tree() {
  mkdir -p "$1/Drivers/LINBO/qemu-test" "$1/Drivers/Vendor" \
    "$1/ProgramData/LINBO/Drivers" "$1/Windows/System32/Tasks" \
    "$1/Users/a/Drivers/LINBOX"
  echo batch > "$1/Drivers/LINBO/pnputil-install.cmd"
  echo inf > "$1/Drivers/LINBO/qemu-test/qemu.inf"
  echo inf > "$1/Drivers/Vendor/vendor.inf"
  echo marker > "$1/ProgramData/LINBO/Drivers/startup-task-ready"
  echo runner > "$1/ProgramData/LINBO/Drivers/Invoke-DriverInstall.ps1"
  echo task > "$1/Windows/System32/Tasks/LINBO-Driver-Install"
  echo user > "$1/Users/a/Drivers/LINBOX/keep"
}

# assert_staging_removed dir: only the staged drivers are gone
assert_staging_removed() {
  # shunit2 evals the conditions in its own function, where $1 is not ours
  CHECK_DIR="$1"
  assertFalse "staged drivers kept in $1" '[ -e "$CHECK_DIR/Drivers/LINBO" ]'
  assertTrue 'C:\Drivers removed' '[ -d "$CHECK_DIR/Drivers" ]'
  assertTrue 'other drivers removed' '[ -f "$CHECK_DIR/Drivers/Vendor/vendor.inf" ]'
  assertTrue 'task marker removed' \
    '[ -f "$CHECK_DIR/ProgramData/LINBO/Drivers/startup-task-ready" ]'
  assertTrue 'task runner removed' \
    '[ -f "$CHECK_DIR/ProgramData/LINBO/Drivers/Invoke-DriverInstall.ps1" ]'
  assertTrue 'task definition removed' \
    '[ -f "$CHECK_DIR/Windows/System32/Tasks/LINBO-Driver-Install" ]'
  assertTrue 'similar name removed' '[ -f "$CHECK_DIR/Users/a/Drivers/LINBOX/keep" ]'
}

# --- prepare_fs() -------------------------------------------------------

test_prepare_fs_removes_staged_drivers() {
  make_windows_tree "$TREE"
  prepare_fs "$TREE" /dev/null > "$SHUNIT_TMPDIR/prepare_fs.log" 2>&1
  assert_staging_removed "$TREE"
}

test_prepare_fs_ignores_case_of_staging_folder() {
  mkdir -p "$TREE/drivers/linbo"
  echo batch > "$TREE/drivers/linbo/pnputil-install.cmd"
  prepare_fs "$TREE" /dev/null > "$SHUNIT_TMPDIR/prepare_fs.log" 2>&1
  assertFalse '[ -e "$TREE/drivers/linbo" ]'
  assertTrue '[ -d "$TREE/drivers" ]'
}

# --- rsync --exclude-from -----------------------------------------------

test_image_rsync_skips_staged_drivers() {
  command -v rsync > /dev/null || startSkipping
  make_windows_tree "$TREE"
  mkdir -p "$SHUNIT_TMPDIR/image"
  rsync -a --exclude-from="$RSYNC_EXCLUDE" --delete --delete-excluded \
    "$TREE/" "$SHUNIT_TMPDIR/image/"
  assert_staging_removed "$SHUNIT_TMPDIR/image"
}

# linbo_sync deletes excluded files on the client as well, so drivers staged
# by an earlier run are gone before linbo_driverpostsync runs again. The
# source keeps C:\Drivers\LINBO, like an image captured before the folder was
# excluded: its copy must not reach the client either.
test_sync_rsync_removes_stale_staged_drivers() {
  command -v rsync > /dev/null || startSkipping
  make_windows_tree "$TREE"
  make_windows_tree "$SHUNIT_TMPDIR/client"
  rsync -a --exclude-from="$RSYNC_EXCLUDE" --delete --delete-excluded \
    "$TREE/" "$SHUNIT_TMPDIR/client/"
  assert_staging_removed "$SHUNIT_TMPDIR/client"
}

. "$(dirname "$0")/shunit2"
