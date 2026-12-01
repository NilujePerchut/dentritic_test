#!/usr/bin/env bash
# Update the pinned goPodder version + hashes in default.nix.
# Src hash: nix-prefetch. vendorHash: the "got:" mismatch trick (set
# lib.fakeHash, read the got: hash in the build failure, paste it back).
# Guarded by the "# goPodder pin" marker in default.nix.
set -euo pipefail
cd "$(dirname "$0")"
latest=$(curl -s https://api.github.com/repos/cbrgm/gopodder/releases/latest | jq -r .tag_name)
version=${latest#v}
src_hash=$(nix-prefetch-url --unpack --type sha256 \
  "https://github.com/cbrgm/gopodder/archive/refs/tags/${latest}.tar.gz" \
  | sed 's/sha256/sha256/')
# For the vendorHash, upstream nixpkgs is authoritative when present:
# https://raw.githubusercontent.com/NixOS/nixpkgs/master/pkgs/by-name/go/gopodder/package.nix
sed -i "s|# goPodder pin.*|# gopodder pin ${latest}|" default.nix
sed -i "s|version = \"[0-9.]*\";|version = \"${version}\";| ; \
  s|hash = \"sha256-[^\"]*\";|hash = \"${src_hash}\";| ; \
  s|vendorHash = \"sha256-[^\"]*\";|vendorHash = \"sha256-@@RUN_ONCE_TO_GET@@\";|" default.nix
echo "Now build once, read the got: vendor hash in the failure, paste it in default.nix."
echo "Or copy version+hashes from nixpkgs master pkgs/by-name/go/gopodder/package.nix if in sync."
