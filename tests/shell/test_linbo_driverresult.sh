#!/bin/sh
#
# test_linbo_driverresult.sh
# ahmed.alani@netzint.de
# 20261202
#
# Reading back what linbo_driverpostsync staged and what pnputil-install.cmd
# left in C:\Drivers\LINBO, against a directory standing in for the mounted
# Windows partition.

SCRIPT="$(dirname "$0")/../../src/linbofs/usr/bin/linbo_driverresult"

oneTimeSetUp() {
  . "$(dirname "$0")/lib/extract_function.sh"
  extract_function "$SCRIPT" valid_image_name valid_token valid_rc read_value \
    install_result driver_result \
    > "$SHUNIT_TMPDIR/linbo_driverresult.sh"
  . "$SHUNIT_TMPDIR/linbo_driverresult.sh"
}

setUp() {
  ROOT="$SHUNIT_TMPDIR/windows"
  rm -rf "$ROOT"
  mkdir -p "$ROOT/Drivers/LINBO"
}

# Stub: a fixed clock.
date() {
  echo "202612031015"
}

staged() {
  printf 'image=%s token=%s\n' "$1" "$2" > "$ROOT/Drivers/LINBO/linbo-staging.txt"
}

# As cmd.exe writes it: '>"file" echo token=... rc=...' ends with CRLF.
batch_result() {
  printf 'token=%s rc=%s\r\n' "$1" "$2" > "$ROOT/Drivers/LINBO/linbo-result.txt"
}

test_reports_a_successful_installation() {
  staged win11 0123456789abcdef
  batch_result 0123456789abcdef 0
  assertEquals \
    "202612031015 install: win11 format=1 token=0123456789abcdef result=installed rc=0" \
    "$(driver_result "$ROOT")"
}

test_classifies_exit_codes_like_the_batch() {
  staged win11 abc123
  for case in 0:installed 1641:installed 3010:installed 259:no-change \
              1:failed 5:failed -536870353:failed; do
    batch_result abc123 "${case%%:*}"
    assertEquals "rc ${case%%:*}: " \
      "result=${case#*:} rc=${case%%:*}" \
      "$(driver_result "$ROOT" | cut -d' ' -f6-)"
  done
}

test_staging_without_result_did_not_run() {
  staged win11 abc123
  assertEquals "result=not-run rc=-" "$(driver_result "$ROOT" | cut -d' ' -f6-)"
}

test_result_of_another_staging_does_not_count() {
  staged win11 abc123
  batch_result def456 0
  assertEquals "result=not-run rc=-" "$(driver_result "$ROOT" | cut -d' ' -f6-)"
}

test_unreadable_exit_code_counts_as_failed() {
  staged win11 abc123
  for rc in "" "-" "12x" "1-2" "99999999999999"; do
    batch_result abc123 "$rc"
    assertEquals "rc '$rc': " "result=failed rc=-" "$(driver_result "$ROOT" | cut -d' ' -f6-)"
  done
}

test_nothing_without_a_valid_staging() {
  driver_result "$ROOT" > /dev/null
  assertEquals "no staging file: " 1 $?

  for staging in "image=win11" "token=abc123" "image=win.11 token=abc123" \
                 "image=win11 token=ABC123" "image=win11 token=" \
                 "image=../win11 token=abc123"; do
    echo "$staging" > "$ROOT/Drivers/LINBO/linbo-staging.txt"
    output="$(driver_result "$ROOT")"
    assertEquals "'$staging': " 1 $?
    assertEquals "'$staging' printed: " "" "$output"
  done
}

test_line_has_the_image_in_field_3_for_the_server() {
  # rsync-pre-download.sh keeps one line per $3 in <host>_drivers-install.status.
  staged win11_pro_edu abc123
  assertEquals "win11_pro_edu" "$(driver_result "$ROOT" | awk '{ print $3 }')"
}

test_read_value_takes_the_first_value_of_the_key() {
  printf 'image=a token=b\r\n' > "$SHUNIT_TMPDIR/values"
  assertEquals "a" "$(read_value "$SHUNIT_TMPDIR/values" image)"
  assertEquals "b" "$(read_value "$SHUNIT_TMPDIR/values" token)"
  assertEquals "" "$(read_value "$SHUNIT_TMPDIR/values" rc)"
  printf 'xtoken=c token=d token=e\n' > "$SHUNIT_TMPDIR/values"
  assertEquals "d" "$(read_value "$SHUNIT_TMPDIR/values" token)"
}

test_restore_reports_before_it_formats_or_syncs() {
  # linbo_sync's restore() must read the result before check_status, which
  # may force a format, and before the file sync deletes C:\Drivers\LINBO.
  restore_body="$(extract_function "$(dirname "$0")/../../src/linbofs/usr/bin/linbo_sync" restore)"
  report="$(echo "$restore_body" | grep -n 'linbo_driverresult "$targetdev"' | cut -d: -f1)"
  first_change="$(echo "$restore_body" | grep -n -E 'check_status|linbo_format|cp_image|sync_image' | head -n 1 | cut -d: -f1)"
  assertNotNull "restore() does not call linbo_driverresult" "$report"
  assertTrue "linbo_driverresult (line $report) runs after line $first_change" \
    "[ '$report' -lt '$first_change' ]"
}

. "$(dirname "$0")/shunit2"
