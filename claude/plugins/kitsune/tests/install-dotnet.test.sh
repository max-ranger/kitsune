#!/bin/bash
# Tests bootstrap/scripts/install-dotnet.sh against a stub curl. The installer it hands out writes the
# host into the file that is already at ~/.dotnet/dotnet, as Microsoft's dotnet-install.sh does. HOME is
# a throwaway folder, so nothing reaches the real ~/.dotnet or ~/.zshrc and nothing is downloaded.
#   bash claude/plugins/kitsune/tests/install-dotnet.test.sh
SCRIPT="$(cd "$(dirname "$0")/../../../../bootstrap/scripts" && pwd)/install-dotnet.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-dotnet.XXXXXX")
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home"
# The host this installer writes prints the version in $T/sdk the way `dotnet --list-sdks` prints an SDK.
cat > "$T/installer" <<STUB
#!/bin/bash
echo "\$*" > "$T/installer-args"
while [ \$# -gt 0 ]; do [ "\$1" = --install-dir ] && dir=\$2; shift; done
mkdir -p "\$dir"
printf '#!/bin/sh\necho "%s [%s/sdk]"\n' "\$(cat "$T/sdk")" "\$dir" > "\$dir/dotnet"
chmod +x "\$dir/dotnet"
STUB
cat > "$T/bin/curl" <<STUB
#!/bin/sh
while [ \$# -gt 0 ]; do [ "\$1" = -o ] && out=\$2; shift; done
cp "$T/installer" "\$out"
STUB
chmod +x "$T/bin/curl"
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}
install() { HOME="$T/home" PATH="$T/bin:$PATH" bash "$SCRIPT" "$@" 2>&1; }
inode() { ls -i "$1" | awk '{print $1}'; }
HOST="$T/home/.dotnet/dotnet"

# ── a first install: the latest LTS goes into ~/.dotnet and the SDKs are listed ──
echo 10.0.100 > "$T/sdk"
out=$(install); rc=$?
check "first install: exit 0" 0 "$rc"
check "first install: the installer gets the LTS channel and ~/.dotnet" "--channel LTS --install-dir $T/home/.dotnet" "$(cat "$T/installer-args")"
check "first install: the SDKs are listed last" "10.0.100 [$T/home/.dotnet/sdk]" "$(printf '%s\n' "$out" | tail -1)"

# ── a second SDK line: the installer writes the newer host into the old file, and the host ends up as a new file ──
before=$(inode "$HOST")
echo 11.0.100 > "$T/sdk"
out=$(install STS); rc=$?
check "second line: exit 0" 0 "$rc"
check "second line: the installer gets the channel that was asked for" "--channel STS --install-dir $T/home/.dotnet" "$(cat "$T/installer-args")"
check "second line: the host is a new file" changed "$([ "$(inode "$HOST")" != "$before" ] && echo changed || echo same)"
check "second line: the host is the one the installer wrote, and it starts" "11.0.100 [$T/home/.dotnet/sdk]" "$("$HOST" --list-sdks 2>&1)"
check "second line: no copy is left next to the host" dotnet "$(ls "$T/home/.dotnet")"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
