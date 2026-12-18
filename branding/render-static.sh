#!/bin/bash
# Fills the brand placeholders in files that are served as-is (installers, web manifests).
# Run by the Docker build.  It edits files in place, so don't run it in a working copy.
set -euo pipefail
cd "$(dirname "$0")/.."
prop() { dotnet msbuild branding/Brand.props -nologo "-getProperty:$1" | tr -d '\r'; }
esc() { printf '%s' "$1" | sed 's/[&|\\]/\\&/g'; }
name=$(prop BrandName); slug=$(prop BrandSlug); unix=$(prop BrandUnixSlug)
[[ "$slug" =~ ^[A-Za-z0-9]+$ ]] || { echo "BrandSlug must contain only letters and digits." >&2; exit 1; }
[[ "$unix" =~ ^[a-z0-9]+$ ]] || { echo "BrandUnixSlug must contain only lowercase letters and digits." >&2; exit 1; }
sed -i -e "s|__BRAND_NAME__|$(esc "$name")|g" -e "s|__BRAND_SLUG__|$slug|g" -e "s|__BRAND_UNIX__|$unix|g" \
    Server/wwwroot/Content/*.sh Server/wwwroot/Content/*.ps1 Server/wwwroot/manifest*.json
