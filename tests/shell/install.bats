#!/usr/bin/env bats

# Hermetic tests for scripts/install.sh: curl, uname, and the release fixtures
# are stubbed so no network is touched. The real sha256sum and tar run.

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  TMP="$(mktemp -d)"
  STUBS="$TMP/stubs"
  FIXTURES="$TMP/fixtures"
  INSTALL_DIR="$TMP/install"
  mkdir -p "$STUBS" "$FIXTURES" "$INSTALL_DIR"

  cat > "$STUBS/uname" <<'STUB'
#!/bin/sh
case "$1" in
  -s) echo Linux ;;
  -m) echo "${FAKE_ARCH:-x86_64}" ;;
  *) echo Linux ;;
esac
STUB
  cat > "$STUBS/curl" <<STUB
#!/bin/sh
out=""
url=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    -o) out="\$2"; shift 2 ;;
    -*) shift ;;
    *) url="\$1"; shift ;;
  esac
done
name="\${url##*/}"
if [ ! -f "$FIXTURES/\$name" ]; then
  echo "stub curl: missing fixture \$name" >&2
  exit 22
fi
cp "$FIXTURES/\$name" "\$out"
STUB
  chmod +x "$STUBS/uname" "$STUBS/curl"

  cat > "$TMP/src-keep-at" <<'BIN'
#!/bin/sh
echo "keep-at 1.2.3-test"
BIN
  chmod +x "$TMP/src-keep-at"
  make_release amd64 "$TMP/src-keep-at"
}

make_release() {
  arch="$1"
  binary="$2"
  work="$TMP/build-$arch"
  mkdir -p "$work"
  cp "$binary" "$work/keep-at"
  tar -C "$work" -czf "$FIXTURES/keep-at_linux_${arch}.tar.gz" keep-at
  rm -rf "$work"
}

write_sums() {
  (cd "$FIXTURES" && sha256sum keep-at_linux_*.tar.gz > SHA256SUMS)
}

teardown() {
  rm -rf "$TMP"
}

run_install() {
  run env PATH="$STUBS:$PATH" FAKE_ARCH="${FAKE_ARCH:-x86_64}" \
    VERSION=v1.2.3 INSTALL_DIR="$INSTALL_DIR" \
    sh "$REPO_ROOT/scripts/install.sh"
}

@test "installs the verified archive for the host architecture" {
  write_sums
  run_install
  [ "$status" -eq 0 ]
  [[ "$output" == *"installed v1.2.3"* ]]
  [[ "$output" == *"keep-at 1.2.3-test"* ]]
  [ -x "$INSTALL_DIR/keep-at" ]
}

@test "picks the arm64 asset on aarch64" {
  make_release arm64 "$TMP/src-keep-at"
  write_sums
  FAKE_ARCH=aarch64 run_install
  [ "$status" -eq 0 ]
  [[ "$output" == *"keep-at_linux_arm64.tar.gz"* ]]
  [ -x "$INSTALL_DIR/keep-at" ]
}

@test "rejects an archive whose checksum does not match" {
  printf '0000000000000000000000000000000000000000000000000000000000000000  keep-at_linux_amd64.tar.gz\n' > "$FIXTURES/SHA256SUMS"
  run_install
  [ "$status" -ne 0 ]
  [[ "$output" == *"checksum verification failed"* ]]
  [ ! -e "$INSTALL_DIR/keep-at" ]
}

@test "rejects a release whose SHA256SUMS has no entry for the asset" {
  printf 'deadbeef  keep-at_linux_386.tar.gz\n' > "$FIXTURES/SHA256SUMS"
  run_install
  [ "$status" -ne 0 ]
  [[ "$output" == *"has no entry for keep-at_linux_amd64.tar.gz"* ]]
  [ ! -e "$INSTALL_DIR/keep-at" ]
}

@test "fails when the release does not publish SHA256SUMS" {
  rm -f "$FIXTURES/SHA256SUMS"
  run_install
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not download SHA256SUMS"* ]]
  [ ! -e "$INSTALL_DIR/keep-at" ]
}
