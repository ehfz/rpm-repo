#!/usr/bin/env bash
# build-rpm.sh — Root dispatcher for ehfz/rpm-repo subprojects
# Maintainer: Safwan Ehfaz Saad (Knoah) <noreply@anrix.org>

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

discover_subprojects() {
    local d
    for d in "${REPO_ROOT}"/*/; do
        [[ -d "${d}" ]] || continue
        local name
        name="$(basename "${d}")"
        case "${name}" in
            scripts|site|dist|public|build|.* ) continue ;;
        esac
        if [[ -x "${d}/build-rpm.sh" || -f "${d}/build-rpm.sh" ]]; then
            printf '%s\n' "${name}"
        fi
    done
}

usage() {
    cat <<EOF
Usage: ./build-rpm.sh [subproject|--all] [subproject-options...] [--publish-local]

Root RPM build dispatcher for ehfz/rpm-repo (Fedora 45 / fc45).

Available subprojects:
$(discover_subprojects | sed 's/^/  - /')

Examples:
  ./build-rpm.sh                          # Build all subprojects (latest upstream)
  ./build-rpm.sh goose-lang               # Build goose-lang (prebuilt-first + fallback)
  ./build-rpm.sh goose-lang --from-source # Compile goose-lang natively on Fedora 45
  ./build-rpm.sh goose-lang --install-deps --publish-local

Options:
  --all              Build all subprojects in rpm-repo (default if none named)
  --list             List discovered subprojects and exit
  --publish-local    Run scripts/publish-repo.sh after building to index ./public
  -h, --help         Show this help message
EOF
}

TARGETS=()
FORWARD_ARGS=()
PUBLISH_LOCAL=0
BUILD_ALL=0

if [[ $# -gt 0 && "$1" != -* ]]; then
    TARGETS+=("$1")
    shift
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        --all)
            BUILD_ALL=1
            shift
            ;;
        --list)
            discover_subprojects
            exit 0
            ;;
        --publish-local)
            PUBLISH_LOCAL=1
            shift
            ;;
        -h|--help)
            if [[ "${#TARGETS[@]}" -eq 1 && -f "${REPO_ROOT}/${TARGETS[0]}/build-rpm.sh" ]]; then
                exec bash "${REPO_ROOT}/${TARGETS[0]}/build-rpm.sh" --help
            fi
            usage
            exit 0
            ;;
        *)
            FORWARD_ARGS+=("$1")
            shift
            ;;
    esac
done

if [[ "${BUILD_ALL}" -eq 1 || "${#TARGETS[@]}" -eq 0 ]]; then
    mapfile -t TARGETS < <(discover_subprojects)
fi

if [[ "${#TARGETS[@]}" -eq 0 ]]; then
    printf '[rpm-repo] ERROR: No subprojects with build-rpm.sh found in %s\n' "${REPO_ROOT}" >&2
    exit 1
fi

for pkg in "${TARGETS[@]}"; do
    pkg_script="${REPO_ROOT}/${pkg}/build-rpm.sh"
    if [[ ! -f "${pkg_script}" ]]; then
        printf '[rpm-repo] ERROR: Unknown subproject "%s" (missing %s)\n' "${pkg}" "${pkg_script}" >&2
        exit 1
    fi
    printf '==> Building subproject: %s\n' "${pkg}"
    bash "${pkg_script}" "${FORWARD_ARGS[@]}"
done

if [[ "${PUBLISH_LOCAL}" -eq 1 ]]; then
    printf '==> Generating local DNF repository metadata in %s/public\n' "${REPO_ROOT}"
    bash "${REPO_ROOT}/scripts/publish-repo.sh" \
        --rpm-dir "${REPO_ROOT}/dist" \
        --site-dir "${REPO_ROOT}/public"
fi
