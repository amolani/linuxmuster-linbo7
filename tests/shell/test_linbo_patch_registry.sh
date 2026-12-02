#!/bin/sh
#
# test_linbo_patch_registry.sh
# ahmed.alani@netzint.de
# 20261202
#
# Wave 1 tests: reged_import_ok() judges a reged run by its exit status and
# its output only. The fixtures reproduce the messages reged (chntpw 140201)
# prints in reged.c and ntreg.c.

SCRIPT="$(dirname "$0")/../../src/linbofs/usr/bin/linbo_patch_registry"

oneTimeSetUp() {
  . "$(dirname "$0")/lib/extract_function.sh"
  extract_function "$SCRIPT" reged_import_ok \
    > "$SHUNIT_TMPDIR/linbo_patch_registry_functions.sh"
  . "$SHUNIT_TMPDIR/linbo_patch_registry_functions.sh"
  OUT="$SHUNIT_TMPDIR/reged.out"
}

import_summary() {
  printf '\nEND OF IMPORT, file <%s>, operation %s!\n' "/tmp/reg.1.00" "$1"
  printf '1 keys\n0 new keys added\n1 values total\n\n'
}

changed_header() {
  printf '\nHives that have changed:\n #  Name\n'
}

test_written_hive_is_success() {
  { import_summary SUCCEEDED; changed_header; printf ' 0  <SOFTWARE> - OK \n'; } > "$OUT"
  reged_import_ok 2 "$OUT"
  assertEquals 0 $?
}

test_unchanged_hive_is_success() {
  { import_summary SUCCEEDED; changed_header; printf 'None!\n\n'; } > "$OUT"
  reged_import_ok 0 "$OUT"
  assertEquals 0 $?
}

test_failed_import_is_failure() {
  { printf 'ERROR: import_reg: unable to change value <!LinboDriverInstall>, new type is 1 while old is 2\n'
    import_summary FAILED; changed_header; printf 'None!\n\n'; } > "$OUT"
  reged_import_ok 0 "$OUT"
  assertNotEquals 0 $?
}

test_failed_write_is_failure() {
  { import_summary SUCCEEDED; changed_header
    printf ' 0  <SOFTWARE> - writeHive: write of SOFTWARE failed: No space left on device.\n'; } > "$OUT"
  reged_import_ok 0 "$OUT"
  assertNotEquals 0 $?
}

test_read_only_fallback_is_failure() {
  { printf 'openHive(SOFTWARE) failed: Read-only file system, trying read-only\n'
    import_summary SUCCEEDED; changed_header; printf ' 0  <SOFTWARE> - OK \n'; } > "$OUT"
  reged_import_ok 2 "$OUT"
  assertNotEquals 0 $?
}

test_missing_signature_is_failure() {
  { printf 'import_reg: ERROR: Windows Registry Editor signature missing on first line\n'
    changed_header; printf 'None!\n\n'; } > "$OUT"
  reged_import_ok 0 "$OUT"
  assertNotEquals 0 $?
}

test_unopenable_hive_is_failure() {
  printf 'Unable to open/read hive SOFTWARE, exiting..\n' > "$OUT"
  reged_import_ok 1 "$OUT"
  assertNotEquals 0 $?
}

test_aborted_reged_is_failure() {
  { printf 'import_reg: WARNING: found key <HKEY_CURRENT_USER\\Software> not matching prefix <HKEY_LOCAL_MACHINE\\SOFTWARE>\n'; } > "$OUT"
  reged_import_ok 134 "$OUT"
  assertNotEquals 0 $?
}

. "$(dirname "$0")/shunit2"
