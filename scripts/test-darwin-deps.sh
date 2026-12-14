#!/usr/bin/env bash
# Unit tests for Homebrew bottle selection in scripts/build-deps-darwin.sh.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/scripts/build-deps-darwin.sh"

# Direct execution without env-darwin.sh must still trip the env guard.
if MSYS_CROSS_ENV_LOADED= bash "$script" >/dev/null 2>&1; then
    echo "FAIL: direct execution without MSYS_CROSS_ENV_LOADED should fail" >&2
    exit 1
fi
echo "PASS env guard"

# Sourcing the script must expose select_brew_bottle without executing main.
# shellcheck source=build-deps-darwin.sh
source "$script"
declare -F select_brew_bottle >/dev/null || {
    echo "FAIL: select_brew_bottle function not defined" >&2
    exit 1
}

assert_select() {
    local label=$1 formula=$2 explicit=$3 json=$4 want_tag=$5 want_url=$6
    local out tag url
    out=$(printf '%s' "$json" | select_brew_bottle "$formula" "$explicit")
    IFS=$'\t' read -r tag url <<< "$out"
    if [[ "$tag" != "$want_tag" || "$url" != "$want_url" ]]; then
        echo "FAIL $label: got ($tag, $url), want ($want_tag, $want_url)" >&2
        exit 1
    fi
    echo "PASS $label"
}

assert_reject() {
    local label=$1 formula=$2 explicit=$3 json=$4
    if printf '%s' "$json" | select_brew_bottle "$formula" "$explicit" >/dev/null 2>&1; then
        echo "FAIL $label: expected failure" >&2
        exit 1
    fi
    echo "PASS $label"
}

json_zlib='{
  "bottle": { "stable": { "files": {
    "arm64_golden_gate": { "url": "https://ghcr.io/v2/homebrew/core/zlib/blobs/sha256:gg" },
    "arm64_tahoe":       { "url": "https://ghcr.io/v2/homebrew/core/zlib/blobs/sha256:tahoe" },
    "arm64_sequoia":     { "url": "https://ghcr.io/v2/homebrew/core/zlib/blobs/sha256:seq" },
    "arm64_linux":       { "url": "https://ghcr.io/v2/homebrew/core/zlib/blobs/sha256:alinux" },
    "x86_64_linux":      { "url": "https://ghcr.io/v2/homebrew/core/zlib/blobs/sha256:xlinux" }
  }}}
}'

json_mpfr='{
  "bottle": { "stable": { "files": {
    "arm64_golden_gate": { "url": "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:gg" },
    "arm64_tahoe":       { "url": "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:tahoe" },
    "arm64_sequoia":     { "url": "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:seq" },
    "arm64_sonoma":      { "url": "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:sonoma" },
    "arm64_ventura":     { "url": "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:ventura" },
    "sonoma":            { "url": "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:xsonoma" },
    "arm64_linux":       { "url": "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:alinux" }
  }}}
}'

json_sorted='{
  "bottle": { "stable": { "files": {
    "arm64_golden_gate": { "url": "https://example.invalid/gg" },
    "arm64_sequoia":     { "url": "https://example.invalid/seq" },
    "arm64_sonoma":      { "url": "https://example.invalid/sonoma" },
    "arm64_tahoe":       { "url": "https://example.invalid/tahoe" }
  }}}
}'

json_future='{
  "bottle": { "stable": { "files": {
    "arm64_future3": { "url": "https://example.invalid/f3" },
    "arm64_future2": { "url": "https://example.invalid/f2" },
    "arm64_future1": { "url": "https://example.invalid/f1" },
    "arm64_linux":   { "url": "https://example.invalid/alinux" }
  }}}
}'

json_no_macos_arm64='{
  "bottle": { "stable": { "files": {
    "sequoia":      { "url": "https://example.invalid/xseq" },
    "arm64_linux":  { "url": "https://example.invalid/alinux" },
    "x86_64_linux": { "url": "https://example.invalid/xlinux" }
  }}}
}'

# Auto-selection picks oldest macOS arm64 bottle and skips arm64_linux.
assert_select "auto zlib without sonoma" zlib "" "$json_zlib" \
    "arm64_sequoia" "https://ghcr.io/v2/homebrew/core/zlib/blobs/sha256:seq"
assert_select "auto mpfr oldest known" mpfr "" "$json_mpfr" \
    "arm64_ventura" "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:ventura"
assert_select "auto sorted keys still picks oldest release" gmp "" "$json_sorted" \
    "arm64_sonoma" "https://example.invalid/sonoma"
assert_select "auto unknown future codenames uses last non-linux arm64" future "" "$json_future" \
    "arm64_future1" "https://example.invalid/f1"
assert_reject "auto rejects when no macOS arm64 bottle exists" linuxonly "" "$json_no_macos_arm64"

# Explicit BREW_ARCH_TAG pins strictly to that tag without silent fallback.
assert_select "explicit tag override" mpfr "arm64_tahoe" "$json_mpfr" \
    "arm64_tahoe" "https://ghcr.io/v2/homebrew/core/mpfr/blobs/sha256:tahoe"
assert_reject "explicit missing tag fails strictly" zlib "arm64_sonoma" "$json_zlib"
