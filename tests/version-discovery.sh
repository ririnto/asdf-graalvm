#!/usr/bin/env bash
set -eo pipefail

root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
probe=$(mktemp -d)
trap 'rm -rf "$probe"' EXIT

cat >"$probe/uname" <<'MOCK'
#!/usr/bin/env sh
case "$1" in
  -s) echo Darwin ;;
  -m) echo arm64 ;;
  *) exit 1 ;;
esac
MOCK
cat >"$probe/curl" <<'MOCK'
#!/usr/bin/env sh
case "$*" in
  *bell-sw.com*) provider=liberica ;;
  *graalvm-ce-builds*) provider=community ;;
  *oracle/graal*) provider=oracle ;;
  *) exit 1 ;;
esac
if [ "$provider" = "$FAIL_PROVIDER" ]; then
  echo "release lookup failed: $provider" >&2
  exit 22
fi
case "$FAIL_PROVIDER:$provider" in
  liberica-empty:liberica) exit 0 ;;
  liberica-object:liberica) echo '{}'; exit 0 ;;
  oracle-multiple:oracle) echo '[] []'; exit 0 ;;
esac
case "$provider" in
  community)
    cat <<'JSON'
[{"draft":false,"prerelease":false,"tag_name":"jdk-25.0.2","assets":[{"name":"graalvm-community-jdk-25.0.2_macos-aarch64_bin.tar.gz","browser_download_url":"https://github.com/graalvm/graalvm-ce-builds/releases/download/jdk-25.0.2/graalvm-community-jdk-25.0.2_macos-aarch64_bin.tar.gz"}]}]
JSON
    ;;
  *) echo '[]' ;;
esac
MOCK
chmod +x "$probe/curl" "$probe/uname"
export PATH="$probe:$PATH"
unset GITHUB_API_TOKEN

result=$(FAIL_PROVIDER='' "$root/bin/list-all")
[ "$result" = '25.0.2' ]
for provider in liberica community oracle; do
  if FAIL_PROVIDER=$provider "$root/bin/list-all" >"$probe/out" 2>"$probe/err"; then
    echo "A failed $provider lookup reported success." >&2
    exit 1
  fi
  if [ -s "$probe/out" ] || ! grep -q "release lookup failed: $provider" "$probe/err"; then
    echo "A failed $provider lookup returned partial data or lost its diagnostic." >&2
    exit 1
  fi
done

for payload in liberica-empty liberica-object oracle-multiple; do
  if FAIL_PROVIDER=$payload "$root/bin/list-all" >"$probe/out" 2>"$probe/err"; then
    echo "The malformed $payload response reported success." >&2
    exit 1
  fi
  if [ -s "$probe/out" ] || ! grep -q 'Expected a release array' "$probe/err"; then
    echo "The malformed $payload response returned partial data or lost its diagnostic." >&2
    exit 1
  fi
done
