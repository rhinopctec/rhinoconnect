#!/bin/bash
# Builds every agent and desktop client and lays them out the way the server serves them.
# Usage: publish-clients.sh <version> <output folder>
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1; out=$2; work=$(mktemp -d)
slug=$(dotnet msbuild branding/Brand.props -nologo -getProperty:BrandSlug | tr -d '\r')
v=("-p:Version=$version" "-p:FileVersion=$version" -c Release -v minimal)
mkdir -p "$out"

agent() { dotnet publish Agent "${v[@]}" -r "$1" --self-contained -o "$work/$1"; }
desktop() { dotnet publish "$1" "${v[@]}" "-p:PublishProfile=$2" "-p:PublishDir=$3/"; }
package() { (cd "$work/$1" && zip -qr "$out/$slug-$2.zip" .); rm -rf "${work:?}/$1"; }

agent win-x64;   desktop Desktop.Win packaged-win-x64 "$work/win-x64/Desktop";       package win-x64 Win-x64
agent win-x86;   desktop Desktop.Win packaged-win-x86 "$work/win-x86/Desktop";       package win-x86 Win-x86
agent linux-x64; desktop Desktop.Linux packaged-linux-x64 "$work/linux-x64/Desktop"; package linux-x64 Linux
agent osx-x64;   package osx-x64 MacOS-x64
agent osx-arm64; package osx-arm64 MacOS-arm64

desktop Desktop.Win desktop-win-x64 "$out/Win-x64"
desktop Desktop.Win desktop-win-x86 "$out/Win-x86"
desktop Desktop.Linux desktop-linux-x64 "$out/Linux-x64"
find "$out" -name '*.pdb' -delete
