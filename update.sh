#!/bin/bash
set -e

if ! command -v git >/dev/null 2>&1; then
    echo "Error: git is not installed." >&2
    exit 1
fi

git config --global --add safe.directory "*" || true

LATEST_VERSION=$(git ls-remote --tags --refs https://github.com/httpsworldview/openmeters | \
    sed 's|.*/tags/||' | \
    sed 's/^v//' | \
    grep -vE 'rc|alpha|beta|dev' | \
    sort -V | \
    tail -n 1 || true)

echo "Latest version : $LATEST_VERSION"

if [ -z "$LATEST_VERSION" ]; then
    echo "Error: Failed to fetch latest version." >&2
    exit 1
fi

if [ -f PKGBUILD ]; then
    CURRENT_VERSION=$(grep -E '^pkgver=' PKGBUILD | cut -d'=' -f2 | tr -d '[:space:]' || true)
else
    CURRENT_VERSION=""
fi

echo "Current version: $CURRENT_VERSION"

if [ "$CURRENT_VERSION" = "$LATEST_VERSION" ]; then
    echo "Current version matches latest remote version, aborting. (ver=$CURRENT_VERSION)"
    exit 0
fi

cp PKGBUILD_BASE PKGBUILD
sed -i "s/@PKGVER@/${LATEST_VERSION}/g" PKGBUILD

# makepkg/updpkgsums refuse to run as root (CI containers run as root).
as_builder() {
    if [ "$(id -u)" -eq 0 ] && command -v runuser >/dev/null 2>&1; then
        id builder >/dev/null 2>&1 || useradd -m builder
        chown -R builder .
        runuser -u builder -- "$@"
    else
        "$@"
    fi
}

if command -v updpkgsums >/dev/null 2>&1; then
    as_builder updpkgsums PKGBUILD
else
    echo "Warning: updpkgsums not found (install pacman-contrib); keeping sha256sums as-is." >&2
fi

if command -v makepkg >/dev/null 2>&1; then
    as_builder makepkg --printsrcinfo > .SRCINFO
else
    echo "Warning: makepkg not found; skipping .SRCINFO regeneration." >&2
fi

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git config user.name "${COMMIT_USERNAME:-github-actions[bot]}"
    git config user.email "${COMMIT_EMAIL:-github-actions[bot]@users.noreply.github.com}"

    git add PKGBUILD .SRCINFO
    if ! git diff --cached --quiet; then
        git commit -m "chore: update openmeters to v${LATEST_VERSION}"
    fi

    if git remote get-url origin >/dev/null 2>&1; then
        git push origin HEAD || echo "Warning: push to origin failed (missing credentials?); continuing." >&2
    else
        echo "Warning: no 'origin' remote configured; skipping push." >&2
    fi
else
    echo "Warning: not a git repository; PKGBUILD/.SRCINFO updated locally only." >&2
fi
