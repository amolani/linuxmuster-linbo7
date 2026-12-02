#!/bin/sh
#
# test_linbo_driverpostsync.sh
# ahmed.alani@netzint.de
# 20260722
#
# Wave 1 tests: argument validation, the RunOnce fallback request and the
# status line for the server, without filesystem, device or network access.

SCRIPT="$(dirname "$0")/../../src/linbofs/usr/bin/linbo_driverpostsync"

oneTimeSetUp() {
  . "$(dirname "$0")/lib/extract_function.sh"
  extract_function "$SCRIPT" valid_image_name valid_profile_name \
    driver_log register_runonce_fallback report_status staging_result \
    > "$SHUNIT_TMPDIR/linbo_driverpostsync_validation.sh"
  . "$SHUNIT_TMPDIR/linbo_driverpostsync_validation.sh"
  extract_function "$(dirname "$0")/../../src/linbofs/usr/share/linbo/shell_functions" cleanlog \
    > "$SHUNIT_TMPDIR/shell_functions_cleanlog.sh"
  . "$SHUNIT_TMPDIR/shell_functions_cleanlog.sh"
}

setUp() {
  DRIVERPOSTSYNC_LOG="$SHUNIT_TMPDIR/driverpostsync.log"
  DRIVERPOSTSYNC_REGISTRY_FILE="$SHUNIT_TMPDIR/driver-install.reg"
  DRIVERPOSTSYNC_REGISTRY_LOG="$SHUNIT_TMPDIR/registry.log"
  PATCHED_REG="$SHUNIT_TMPDIR/patched.reg"
  : > "$DRIVERPOSTSYNC_LOG"
  rm -f "$PATCHED_REG"
  DRIVERPOSTSYNC_STATUS_FILE="$SHUNIT_TMPDIR/drivers.status"
  SENT_STATUS="$SHUNIT_TMPDIR/sent.status"
  rm -f "$DRIVERPOSTSYNC_STATUS_FILE" "$SENT_STATUS"
  DRIVERPOSTSYNC_IMAGE="win11"
  unset MATCHED_FOLDERS INF_COUNT DRIVERPOSTSYNC_INSTALL_METHOD DRIVERPOSTSYNC_RC
  unset DRIVERPOSTSYNC_BATCH_READY
  SEND_STATUS=0
}

# Stubs: a fixed clock, and sendlog keeps what it would upload.
date() {
  echo "202612021430"
}

sendlog() {
  cp "$1" "$SENT_STATUS"
  return "$SEND_STATUS"
}

# Stub: keeps the requested registry file and returns $PATCH_STATUS.
linbo_patch_registry() {
  cp "$1" "$PATCHED_REG"
  echo "patch helper output"
  return "$PATCH_STATUS"
}

repeat_char() {
  awk -v count="$1" 'BEGIN { for (i = 0; i < count; i++) printf "a" }'
}

test_valid_image_name_accepts_supported_names() {
  valid_image_name "win11"
  assertEquals 0 $?
  valid_image_name "win11_2026-test"
  assertEquals 0 $?
  valid_image_name "$(repeat_char 100)"
  assertEquals 0 $?
}

test_valid_image_name_rejects_unsafe_or_oversized_names() {
  for value in "" "../win11" "win11.qcow2" "win 11" "win*" "$(repeat_char 101)"; do
    valid_image_name "$value"
    assertNotEquals "image '$value' should be rejected: " 0 $?
  done
}

test_valid_profile_name_accepts_supported_names() {
  for value in "Lenovo-21L4" "intel.graphics" "com10" "$(repeat_char 100)"; do
    valid_profile_name "$value"
    assertEquals "profile '$value' should be accepted: " 0 $?
  done
}

test_valid_profile_name_rejects_unsafe_names() {
  for value in "" ".hidden" "-profile" "_profile" "../profile" "profile/child" "profile name" "profile?" "profile." "$(repeat_char 101)"; do
    valid_profile_name "$value"
    assertNotEquals "profile '$value' should be rejected: " 0 $?
  done
}

test_valid_profile_name_rejects_windows_reserved_names() {
  for value in "aux" "CON" "nul.inf" "PrN" "com1" "COM9.driver" "lpt1" "LPT9.inf" "pnputil-install.cmd" "PnPUtil-Install.CMD"; do
    valid_profile_name "$value"
    assertNotEquals "reserved profile '$value' should be rejected: " 0 $?
  done
}

test_runonce_fallback_requests_only_the_install_command() {
  PATCH_STATUS=0
  register_runonce_fallback 3 > /dev/null
  assertEquals 0 $?
  cat > "$SHUNIT_TMPDIR/expected.reg" << 'REG'
Windows Registry Editor Version 5.00

[HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce]
"!LinboDriverInstall"="cmd.exe /d /s /c C:\\Drivers\\LINBO\\pnputil-install.cmd"
REG
  diff "$SHUNIT_TMPDIR/expected.reg" "$PATCHED_REG" > /dev/null
  assertEquals "unexpected registry request: " 0 $?
  # reged stores "name"=- as the string "-" instead of deleting the value.
  grep -q '=-' "$PATCHED_REG"
  assertNotEquals "registry request must not contain deletions: " 0 $?
}

test_runonce_fallback_logs_success_only_for_a_patched_registry() {
  PATCH_STATUS=0
  register_runonce_fallback 3 > /dev/null
  grep -q "RunOnce fallback registered for 3 INF files" "$DRIVERPOSTSYNC_LOG"
  assertEquals "success not logged: " 0 $?
  assertEquals "install method: " "runonce" "$DRIVERPOSTSYNC_INSTALL_METHOD"
  grep -q "patch helper output" "$DRIVERPOSTSYNC_LOG"
  assertEquals "helper output not logged: " 0 $?

  : > "$DRIVERPOSTSYNC_LOG"
  PATCH_STATUS=1
  register_runonce_fallback 3 > /dev/null
  assertEquals "registry failure must stay a warning: " 0 $?
  grep -q "RunOnce fallback registered" "$DRIVERPOSTSYNC_LOG"
  assertNotEquals "success logged after a failed patch: " 0 $?
  grep -q "linbo_patch_registry returned 1; RunOnce fallback not registered" "$DRIVERPOSTSYNC_LOG"
  assertEquals "failure not logged: " 0 $?
  assertEquals "install method: " "none" "$DRIVERPOSTSYNC_INSTALL_METHOD"
}

test_runonce_fallback_removes_its_temporary_files() {
  PATCH_STATUS=0
  register_runonce_fallback 1 > /dev/null
  assertFalse "registry file left behind" "[ -e '$DRIVERPOSTSYNC_REGISTRY_FILE' ]"
  assertFalse "registry log left behind" "[ -e '$DRIVERPOSTSYNC_REGISTRY_LOG' ]"
}

test_report_status_uploads_the_documented_line() {
  MATCHED_FOLDERS=" lenovo-21l4 hp-840"
  INF_COUNT=12
  DRIVERPOSTSYNC_INSTALL_METHOD="task"
  DRIVERPOSTSYNC_RC=0
  report_status staged
  assertEquals 0 $?
  assertEquals \
    "202612021430 drivers: win11 format=1 result=staged profiles=lenovo-21l4,hp-840 inf=12 install=task rc=0" \
    "$(cat "$SENT_STATUS")"
}

test_report_status_fills_in_fields_an_early_exit_never_set() {
  report_status cleanup
  assertEquals \
    "202612021430 drivers: win11 format=1 result=cleanup profiles=- inf=0 install=- rc=0" \
    "$(cat "$SENT_STATUS")"
}

test_report_status_puts_the_image_in_field_3_for_the_server() {
  # rsync-pre-download.sh keeps one line per $3 in <host>_drivers.status.
  MATCHED_FOLDERS=" a b c"
  report_status staged
  assertEquals "win11" "$(awk '{ print $3 }' "$SENT_STATUS")"
  assertEquals 1 "$(wc -l < "$SENT_STATUS")"
}

test_cleanlog_leaves_the_status_line_intact() {
  MATCHED_FOLDERS=" lenovo-21l4"
  INF_COUNT=3
  report_status staged
  expected="$(cat "$SENT_STATUS")"
  cleanlog "$SENT_STATUS"
  assertEquals "$expected" "$(cat "$SENT_STATUS")"
}

test_report_status_never_fails_the_run() {
  SEND_STATUS=1
  report_status staged
  assertEquals "a failed upload must not count: " 0 $?

  DRIVERPOSTSYNC_STATUS_FILE="$SHUNIT_TMPDIR/missing-dir/drivers.status"
  rm -f "$SENT_STATUS"
  report_status staged
  assertEquals "an unwritable status file must not count: " 0 $?
  assertFalse "nothing to upload without a status file" "[ -e '$SENT_STATUS' ]"
}

# The main body of linbo_driverpostsync sets BATCH_READY=1 only with INF files
# in a prepared target and a written batch, and RC=1 with every failure,
# including a target it could not prepare.
test_staging_result_classifies_the_run() {
  DRIVERPOSTSYNC_RC=0
  MATCHED_FOLDERS=""
  DRIVERPOSTSYNC_BATCH_READY=0
  assertEquals "no-match" "$(staging_result)"

  MATCHED_FOLDERS=" hp-840"
  DRIVERPOSTSYNC_BATCH_READY=1
  assertEquals "staged" "$(staging_result)"

  DRIVERPOSTSYNC_BATCH_READY=0
  assertEquals "no-inf" "$(staging_result)"
}

test_staging_result_counts_errors_when_nothing_was_staged() {
  DRIVERPOSTSYNC_RC=1

  # A target that could not be cleared may still hold earlier drivers.
  MATCHED_FOLDERS=""
  DRIVERPOSTSYNC_BATCH_READY=0
  assertEquals "failed" "$(staging_result)"

  # A matched profile that failed to download leaves no INF files.
  MATCHED_FOLDERS=" hp-840"
  DRIVERPOSTSYNC_BATCH_READY=0
  assertEquals "failed" "$(staging_result)"

  # Another profile failed, but drivers were staged.
  MATCHED_FOLDERS=" hp-840"
  DRIVERPOSTSYNC_BATCH_READY=1
  assertEquals "staged" "$(staging_result)"
}

. "$(dirname "$0")/shunit2"
