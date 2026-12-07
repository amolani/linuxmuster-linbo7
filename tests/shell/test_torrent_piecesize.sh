#!/bin/sh
#
# Filename     : test_torrent_piecesize.sh
# Description  : piece size of new torrents, same on server and client
# Assisted by  : Claude
# Date         : 20261207
#
# torrent_piecesize() picks the piece size of a new torrent from the image
# size, or takes TORRENT_PIECESIZE from /etc/default/linbo-torrent. The
# server (linbo-torrent create) and the client (linbo_mktorrent after an
# image upload) each have a copy. buildtorrent gives the same torrent hash
# for the same image and piece size, so both copies have to pick the same
# size: otherwise a torrent rebuilt on the server gets another hash than the
# one the client uploaded, and every client downloads the whole image again
# (linbo_download_image removes the cached image when the hashes differ).
#
# linbo-torrent is a bash script, so its copy and create() run under bash
# here; the shell_functions copy runs under the shell running the tests.
# buildtorrent, btcheck and linbo-torrent itself are stubs on PATH.

SERVER="$(dirname "$0")/../../src/serverfs/usr/sbin/linbo-torrent"
CLIENT="$(dirname "$0")/../../src/linbofs/usr/share/linbo/shell_functions"
MKTORRENT="$(dirname "$0")/../../src/linbofs/usr/bin/linbo_mktorrent"
TEMPLATE="$(dirname "$0")/../../src/serverfs/usr/share/linuxmuster/templates/linbo-torrent"

MIB=1048576

oneTimeSetUp() {
  . "$(dirname "$0")/lib/extract_function.sh"
  extract_function "$SERVER" torrent_piecesize > "$SHUNIT_TMPDIR/server_piecesize.sh"
  extract_function "$CLIENT" torrent_piecesize > "$SHUNIT_TMPDIR/client_piecesize.sh"
  extract_function "$SERVER" torrent_piecesize save_hash create > "$SHUNIT_TMPDIR/server_create.sh"
  . "$SHUNIT_TMPDIR/client_piecesize.sh"
  mkdir -p "$SHUNIT_TMPDIR/bin"
  # buildtorrent stub: logs its arguments, writes the output file
  cat > "$SHUNIT_TMPDIR/bin/buildtorrent" <<'EOF'
#!/bin/sh
echo "$*" > "$BUILDTORRENT_LOG"
for last; do :; done
echo torrent > "$last"
EOF
  cat > "$SHUNIT_TMPDIR/bin/btcheck" <<'EOF'
#!/bin/sh
echo "Torrent Hash : 0123456789abcdef0123456789abcdef01234567"
EOF
  # linbo-torrent stub: no running session, start is logged
  cat > "$SHUNIT_TMPDIR/bin/linbo-torrent" <<'EOF'
#!/bin/sh
echo "$*" >> "$LINBO_TORRENT_LOG"
EOF
  chmod 755 "$SHUNIT_TMPDIR/bin/buildtorrent" "$SHUNIT_TMPDIR/bin/btcheck" \
    "$SHUNIT_TMPDIR/bin/linbo-torrent"
}

setUp() {
  BUILDTORRENT_LOG="$SHUNIT_TMPDIR/buildtorrent.log"
  LINBO_TORRENT_LOG="$SHUNIT_TMPDIR/linbo-torrent.log"
  IMAGEDIR="$SHUNIT_TMPDIR/images/noble"
  rm -rf "$SHUNIT_TMPDIR/images" "$BUILDTORRENT_LOG" "$LINBO_TORRENT_LOG"
  mkdir -p "$IMAGEDIR"
}

# server copy of torrent_piecesize under bash
server_piecesize() {
  bash -c '. "$1" && shift && torrent_piecesize "$@"' sh "$SHUNIT_TMPDIR/server_piecesize.sh" "$@"
}

# runs create() of linbo-torrent for an image, without starting the seeder
run_create() {
  BUILDTORRENT_LOG="$BUILDTORRENT_LOG" LINBO_TORRENT_LOG="$LINBO_TORRENT_LOG" \
    PATH="$SHUNIT_TMPDIR/bin:$PATH" IMGLIST="$1" START=no serverip=10.0.0.1 \
    TORRENT_PIECESIZE="$2" \
    bash -c '. "$1" && create' sh "$SHUNIT_TMPDIR/server_create.sh" > /dev/null 2>&1
}

test_server_and_client_copies_are_identical() {
  assertTrue 'torrent_piecesize not found in linbo-torrent' "[ -s '$SHUNIT_TMPDIR/server_piecesize.sh' ]"
  assertTrue 'torrent_piecesize differs between linbo-torrent and shell_functions' \
    "cmp -s '$SHUNIT_TMPDIR/server_piecesize.sh' '$SHUNIT_TMPDIR/client_piecesize.sh'"
}

test_images_up_to_10000_pieces_of_4_mib_get_4_mib() {
  assertEquals 22 "$(torrent_piecesize 1)"
  assertEquals 22 "$(torrent_piecesize $((7 * 1024 * MIB)))"
  assertEquals 22 "$(torrent_piecesize $((10000 * 4 * MIB)))"
}

test_larger_images_get_8_mib() {
  assertEquals 23 "$(torrent_piecesize $((10000 * 4 * MIB + 1)))"
  assertEquals 23 "$(torrent_piecesize $((10000 * 8 * MIB)))"
}

test_largest_images_get_16_mib() {
  assertEquals 24 "$(torrent_piecesize $((10000 * 8 * MIB + 1)))"
  # no more than 16 MiB, even with more than 10000 pieces then
  assertEquals 24 "$(torrent_piecesize $((1024 * 1024 * MIB)))"
}

test_missing_or_invalid_size_gets_4_mib() {
  assertEquals 22 "$(torrent_piecesize "")"
  assertEquals 22 "$(torrent_piecesize 0)"
  assertEquals 22 "$(torrent_piecesize 12x)"
}

test_valid_setting_wins() {
  assertEquals 18 "$(torrent_piecesize $((10000 * 8 * MIB + 1)) 18)"
  assertEquals 24 "$(torrent_piecesize 1 24)"
  assertEquals 20 "$(torrent_piecesize "" 20)"
}

test_invalid_setting_is_ignored_with_a_warning() {
  for value in 17 25 4M 022 abc; do
    assertEquals "setting $value" 23 "$(torrent_piecesize $((10000 * 4 * MIB + 1)) "$value" 2> /dev/null)"
    assertContains "setting $value" "$(torrent_piecesize 1 "$value" 2>&1 > /dev/null)" "TORRENT_PIECESIZE=$value"
  done
}

test_empty_setting_gives_no_warning() {
  assertNull "$(torrent_piecesize 1 "" 2>&1 > /dev/null)"
}

test_server_copy_picks_the_same_sizes_under_bash() {
  for size in 1 $((10000 * 4 * MIB)) $((10000 * 4 * MIB + 1)) $((10000 * 8 * MIB + 1)); do
    assertEquals "size $size" "$(torrent_piecesize "$size")" "$(server_piecesize "$size")"
  done
  assertEquals 20 "$(server_piecesize 1 20)"
  assertEquals 22 "$(server_piecesize 1 25 2> /dev/null)"
}

test_create_passes_the_piece_size_to_buildtorrent() {
  echo image > "$IMAGEDIR/noble.qcow2"
  run_create "$IMAGEDIR/noble.qcow2" ""
  assertContains "$(cat "$BUILDTORRENT_LOG")" "-L 22 "
  assertTrue 'torrent not written' "[ -s '$IMAGEDIR/noble.qcow2.torrent' ]"
  assertEquals 0123456789abcdef0123456789abcdef01234567 "$(cat "$IMAGEDIR/noble.qcow2.hash")"
}

test_create_uses_the_setting() {
  echo image > "$IMAGEDIR/noble.qcow2"
  run_create "$IMAGEDIR/noble.qcow2" 20
  assertContains "$(cat "$BUILDTORRENT_LOG")" "-L 20 "
}

test_create_reads_the_size_of_the_image() {
  # sparse file, takes no space
  truncate -s $((10000 * 4 * MIB + 1)) "$IMAGEDIR/noble.qcow2"
  run_create "$IMAGEDIR/noble.qcow2" ""
  assertContains "$(cat "$BUILDTORRENT_LOG")" "-L 23 "
}

test_linbo_mktorrent_passes_the_piece_size_to_buildtorrent() {
  assertTrue 'linbo_mktorrent does not pick the piece size with torrent_piecesize' \
    "grep -q 'piecesize=\"\$(torrent_piecesize \"\$(get_filesize \"\$1\")\" \"\$TORRENT_PIECESIZE\")\"' '$MKTORRENT'"
  assertTrue 'linbo_mktorrent does not pass the piece size to buildtorrent' \
    "grep -q '^buildtorrent -L \"\$piecesize\" ' '$MKTORRENT'"
  assertTrue 'linbo_mktorrent does not read /etc/default/linbo-torrent' \
    "grep -q '^\[ -e /etc/default/linbo-torrent \] && source /etc/default/linbo-torrent$' '$MKTORRENT'"
}

test_template_leaves_the_setting_unset() {
  # unset means automatic, also in conf files without the setting
  assertFalse 'template sets TORRENT_PIECESIZE' "grep -q '^TORRENT_PIECESIZE=' '$TEMPLATE'"
  assertTrue 'template does not document TORRENT_PIECESIZE' "grep -q '^#TORRENT_PIECESIZE=' '$TEMPLATE'"
}

. "$(dirname "$0")/shunit2"
