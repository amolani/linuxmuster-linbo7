#!/bin/sh
#
# test_linbo_driverpostsync.sh
# ahmed.alani@netzint.de
# 20260722
#
# Wave 1 tests: argument validation and the RunOnce fallback request without
# filesystem, device or network access.

SCRIPT="$(dirname "$0")/../../src/linbofs/usr/bin/linbo_driverpostsync"

oneTimeSetUp() {
  . "$(dirname "$0")/lib/extract_function.sh"
  extract_function "$SCRIPT" valid_image_name valid_profile_name \
    driver_log register_runonce_fallback \
    > "$SHUNIT_TMPDIR/linbo_driverpostsync_validation.sh"
  . "$SHUNIT_TMPDIR/linbo_driverpostsync_validation.sh"
}

setUp() {
  DRIVERPOSTSYNC_LOG="$SHUNIT_TMPDIR/driverpostsync.log"
  DRIVERPOSTSYNC_REGISTRY_FILE="$SHUNIT_TMPDIR/driver-install.reg"
  DRIVERPOSTSYNC_REGISTRY_LOG="$SHUNIT_TMPDIR/registry.log"
  PATCHED_REG="$SHUNIT_TMPDIR/patched.reg"
  : > "$DRIVERPOSTSYNC_LOG"
  rm -f "$PATCHED_REG"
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
}

test_runonce_fallback_removes_its_temporary_files() {
  PATCH_STATUS=0
  register_runonce_fallback 1 > /dev/null
  assertFalse "registry file left behind" "[ -e '$DRIVERPOSTSYNC_REGISTRY_FILE' ]"
  assertFalse "registry log left behind" "[ -e '$DRIVERPOSTSYNC_REGISTRY_LOG' ]"
}

. "$(dirname "$0")/shunit2"
