#!/usr/bin/env bash
# Package a freshly built compiler and smoke-test the exact published layout.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="${1:?supply the package version}"
compiler="${2:?supply the freshly built compiler}"
destination="${3:?supply the output directory}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.-]+)?$ ]] || { echo 'Invalid package version' >&2; exit 1; }
[[ -x "$compiler" ]] || { echo 'Missing fresh Nova compiler' >&2; exit 1; }
mkdir -p "$destination"
destination="$(cd "$destination" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
name="nova-$version-aarch64-apple-darwin"

mkdir -p "$scratch/stage/$name" "$scratch/install" "$scratch/work" "$scratch/home" "$scratch/tmp"
cp "$compiler" "$scratch/stage/$name/nova"
cp -R "$root/runtime" "$scratch/stage/$name/runtime"
cp "$root/README.md" "$scratch/stage/$name/README.md"
tar -C "$scratch/stage" -czf "$scratch/$name.tar.gz" "$name"
tar -C "$scratch/install" -xzf "$scratch/$name.tar.gz"

# Run as a new user environment outside the checkout, with host tools only.
# The archive's Nova must find its own adjacent runtime without an override.
(
  cd "$scratch/work"
  clean=(/usr/bin/env -i "HOME=$scratch/home" "TMPDIR=$scratch/tmp" PATH=/usr/bin:/bin:/usr/sbin:/sbin)
  nova="$scratch/install/$name/nova"
  [[ "$("${clean[@]}" "$nova" --version)" == "nova $version" ]] || {
    echo "Packaged compiler version does not match $version" >&2; exit 1;
  }
  cat > smoke.nova <<'NOVA'
import std.io { println }

fn main() {
    println("nova-archive-smoke")
}
NOVA
  "${clean[@]}" "$nova" build smoke.nova "$scratch/work/smoke"
  [[ "$("${clean[@]}" "$scratch/work/smoke")" == nova-archive-smoke ]] || {
    echo 'Packaged compiler smoke output did not match' >&2; exit 1;
  }
)
mv "$scratch/$name.tar.gz" "$destination/$name.tar.gz"
printf 'Verified packaged compiler and native Hello World: %s\n' "$name"
