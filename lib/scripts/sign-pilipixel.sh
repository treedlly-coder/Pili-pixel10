#!/usr/bin/env bash
# Run locally from the repository root, never with a CI-provided private key.
set -euo pipefail
umask 077
[[ -z ${CI:-} ]] || { echo "Offline signing only" >&2; exit 2; }
if (( $# != 3 && $# != 4 )); then
  echo "Usage: $0 apksig.jar input.unsigned key-directory [previous.apk]" >&2
  exit 2
fi
jar=$1
shift
input=$1
# Pin the library before putting it on the class path.
expected=c070ed1394629d74641aa0906f60b2ffa1ee77e6366a1f93437f59717b1aeb89
[[ $(sha256sum < "$jar" | cut -d' ' -f1) == "$expected" ]] || {
  echo "Expected the official apksig 8.9.1 library" >&2
  exit 1
}
[[ -f "$input" && -f "$input.sha256" ]] || exit 2
read -r digest filename < "$input.sha256"
[[ $filename == "$(basename "$input")" && $digest =~ ^[0-9a-f]{64}$ ]] || exit 2
[[ $(sha256sum < "$input" | cut -d' ' -f1) == "$digest" ]] || {
  echo "Input checksum mismatch" >&2
  exit 1
}
java --class-path "$jar" lib/scripts/PiliPixelSigner.java "$@"
(
  cd "$(dirname "$input")"
  output="$(basename "${input%.unsigned}").apk"
  sha256sum "$output" > "$output.sha256"
  sha256sum --check "$output.sha256"
)
