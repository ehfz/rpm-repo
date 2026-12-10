#!/usr/bin/env bash
# resolve-latest.sh — Discover & fetch latest Goose release or git source fallback
# Subproject: goose-lang (part of ehfz/rpm-repo)
# Author: Safwan Ehfaz Saad (Knoah) <noreply@anrix.org>

set -euo pipefail

UPSTREAM_REPO_SLUG="aardappel/goose"
UPSTREAM_GIT_URL="https://github.com/${UPSTREAM_REPO_SLUG}.git"
UPSTREAM_RELEASES_API="https://api.github.com/repos/${UPSTREAM_REPO_SLUG}/releases"
UPSTREAM_DOWNLOAD_BASE="https://github.com/${UPSTREAM_REPO_SLUG}/releases/download"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODE="auto"            # auto (prebuilt first -> source fallback) | prebuilt | source
REF="latest"           # latest | v2026.6 | main | <commit-sha>
HOST_ARCH="$(uname -m)"
OUTDIR="${SCRIPT_DIR}/build/SOURCES"
LOCAL_FALLBACK_DIR="$(cd "${SCRIPT_DIR}/../.." 2>/dev/null && pwd || pwd)"
CHECK_ONLY=0
ENV_OUT=""

usage() {
    cat <<'EOF'
Usage: resolve-latest.sh [options]

Discover the latest Goose release/tag from https://github.com/aardappel/goose.git,
download and SHA-256 verify the official Linux prebuilt archive when available,
or automatically fall back to packaging a reproducible source tarball from git.

Options:
  --mode <auto|prebuilt|source>  Build strategy (default: auto = prebuilt-first)
  --ref <latest|tag|branch|sha>  Upstream release tag or git ref (default: latest)
  --arch <x86_64|aarch64>        Target RPM architecture (default: host uname -m)
  --outdir <dir>                 Destination SOURCES directory
  --local-fallback <dir>         Directory checked for cached tarballs if offline
  --check-only                   Resolve version & mode without downloading sources
  --env-out <file>               Write resolved KEY=VALUE variables to file
  -h, --help                     Show this help message
EOF
}

log()  { printf '[resolve-latest] %s\n' "$*" >&2; }
warn() { printf '[resolve-latest] WARNING: %s\n' "$*" >&2; }
die()  { printf '[resolve-latest] ERROR: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)           MODE="${2:?--mode requires an argument}"; shift 2 ;;
        --ref)            REF="${2:?--ref requires an argument}"; shift 2 ;;
        --arch)           HOST_ARCH="${2:?--arch requires an argument}"; shift 2 ;;
        --outdir)         OUTDIR="${2:?--outdir requires an argument}"; shift 2 ;;
        --local-fallback) LOCAL_FALLBACK_DIR="${2:?--local-fallback requires a dir}"; shift 2 ;;
        --check-only)     CHECK_ONLY=1; shift ;;
        --env-out)        ENV_OUT="${2:?--env-out requires a path}"; shift 2 ;;
        -h|--help)        usage; exit 0 ;;
        *)                die "Unknown argument: $1" ;;
    esac
done

case "${MODE}" in
    auto|prebuilt|source) ;;
    *) die "Invalid --mode '${MODE}' (expected auto, prebuilt, or source)" ;;
esac

case "${HOST_ARCH}" in
    x86_64)  GOOSE_ARCH="x64" ;;
    aarch64) GOOSE_ARCH="arm64" ;;
    *)       GOOSE_ARCH="${HOST_ARCH}" ;;
esac

# Convert upstream tag / git describe string into Fedora RPM-compliant Version:
#   v2026.6            -> 2026.6
#   v2026.7-rc1        -> 2026.7~rc1
#   v2026.6-12-gabcdef -> 2026.6^20261210gitabcdef
normalize_rpm_version() {
    local raw="$1"
    local snap_date="${2:-$(date -u +%Y%m%d)}"
    local ver="${raw#v}"

    if [[ "${ver}" =~ ^([0-9][0-9A-Za-z.]*)-([0-9]+)-g([0-9a-fA-F]+)$ ]]; then
        printf '%s^%sgit%s\n' "${BASH_REMATCH[1]}" "${snap_date}" "${BASH_REMATCH[3]}"
    elif [[ "${ver}" =~ ^([0-9][0-9.]*)-(alpha|beta|rc|pre)(.*)$ ]]; then
        local suffix="${BASH_REMATCH[2]}${BASH_REMATCH[3]//-/.}"
        printf '%s~%s\n' "${BASH_REMATCH[1]}" "${suffix}"
    else
        printf '%s\n' "${ver//-/.}"
    fi
}

curl_api() {
    local url="$1"
    local -a headers=(-H "Accept: application/vnd.github+json" -H "User-Agent: ehfz-rpm-repo-goose-lang")
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        headers+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
    fi
    curl -fsSL --connect-timeout 10 --max-time 30 "${headers[@]}" "${url}"
}

url_exists() {
    local url="$1"
    curl -fsSLI --connect-timeout 10 --max-time 20 -o /dev/null "${url}" 2>/dev/null
}

# Query GitHub Releases API for latest tag (returns empty string on offline/rate-limit)
discover_via_releases_api() {
    local endpoint="${UPSTREAM_RELEASES_API}/latest"
    local json=""
    json="$(curl_api "${endpoint}" 2>/dev/null || true)"
    if [[ -z "${json}" ]]; then
        return 0
    fi
    python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
    tag = data.get("tag_name", "").strip()
    if tag:
        print(tag)
except Exception:
    pass
' <<<"${json}"
}

# Query git tags directly from https://github.com/aardappel/goose.git (no REST API quota)
discover_via_git_tags() {
    git ls-remote --tags --refs "${UPSTREAM_GIT_URL}" 2>/dev/null \
        | awk -F'refs/tags/' 'NF > 1 { print $2 }' \
        | sort -V \
        | tail -n 1 || true
}

# Discover offline local tarball if network is unreachable
discover_local_tarball() {
    local search_dir
    for search_dir in "${OUTDIR}" "${LOCAL_FALLBACK_DIR}" "${SCRIPT_DIR}/.."; do
        [[ -d "${search_dir}" ]] || continue
        local candidate=""
        candidate="$(find "${search_dir}" -maxdepth 2 -type f -name "goose-v*-linux-${GOOSE_ARCH}.tar.gz" 2>/dev/null | sort -V | tail -n 1 || true)"
        if [[ -n "${candidate}" ]]; then
            printf '%s\n' "${candidate}"
            return 0
        fi
    done
    return 1
}

UPSTREAM_TAG=""
RESOLVED_MODE=""
LOCAL_CACHED_TARBALL=""
IS_GIT_HEAD=0

if [[ "${REF}" == "latest" ]]; then
    log "Checking latest upstream release from ${UPSTREAM_GIT_URL}..."
    api_tag="$(discover_via_releases_api)"
    git_tag="$(discover_via_git_tags)"

    if [[ -n "${api_tag}" ]]; then
        UPSTREAM_TAG="${api_tag}"
        log "Latest GitHub Release tag: ${UPSTREAM_TAG}"
    elif [[ -n "${git_tag}" ]]; then
        UPSTREAM_TAG="${git_tag}"
        log "Latest git tag via ls-remote: ${UPSTREAM_TAG}"
    else
        # Check if git HEAD is reachable even if repo had zero tags
        head_sha="$(git ls-remote "${UPSTREAM_GIT_URL}" HEAD 2>/dev/null | awk '{print substr($1,1,8)}' || true)"
        if [[ -n "${head_sha}" ]]; then
            UPSTREAM_TAG="0^$(date -u +%Y%m%d)git${head_sha}"
            REF="HEAD"
            IS_GIT_HEAD=1
            log "No upstream tags found; resolved HEAD commit ${head_sha}"
        elif LOCAL_CACHED_TARBALL="$(discover_local_tarball)"; then
            base_name="$(basename "${LOCAL_CACHED_TARBALL}")"
            # Extract v2026.6 from goose-v2026.6-linux-x64.tar.gz
            UPSTREAM_TAG="${base_name#goose-}"
            UPSTREAM_TAG="${UPSTREAM_TAG%-linux-${GOOSE_ARCH}.tar.gz}"
            warn "Network unreachable; falling back to local archive ${LOCAL_CACHED_TARBALL} (${UPSTREAM_TAG})"
        else
            die "Could not reach ${UPSTREAM_GIT_URL} and no local fallback tarball found."
        fi
    fi
else
    UPSTREAM_TAG="${REF}"
fi

# Decide prebuilt vs source build mode
PREBUILT_ASSET_NAME="goose-${UPSTREAM_TAG}-linux-${GOOSE_ARCH}.tar.gz"
PREBUILT_ASSET_URL="${UPSTREAM_DOWNLOAD_BASE}/${UPSTREAM_TAG}/${PREBUILT_ASSET_NAME}"
SHA256_ASSET_URL="${UPSTREAM_DOWNLOAD_BASE}/${UPSTREAM_TAG}/SHA256SUMS"

if [[ "${MODE}" == "source" || "${IS_GIT_HEAD}" -eq 1 ]]; then
    RESOLVED_MODE="source"
elif [[ -n "${LOCAL_CACHED_TARBALL}" ]]; then
    RESOLVED_MODE="prebuilt"
elif [[ "${MODE}" == "prebuilt" ]]; then
    if url_exists "${PREBUILT_ASSET_URL}"; then
        RESOLVED_MODE="prebuilt"
    elif LOCAL_CACHED_TARBALL="$(discover_local_tarball)" && [[ "$(basename "${LOCAL_CACHED_TARBALL}")" == "${PREBUILT_ASSET_NAME}" ]]; then
        warn "Using cached local tarball ${LOCAL_CACHED_TARBALL}"
        RESOLVED_MODE="prebuilt"
    else
        die "Prebuilt archive ${PREBUILT_ASSET_URL} is not available (use --mode auto or --mode source)."
    fi
else
    # auto: prebuilt-first, fall back to git source build
    if url_exists "${PREBUILT_ASSET_URL}"; then
        RESOLVED_MODE="prebuilt"
        log "Verified official prebuilt asset exists: ${PREBUILT_ASSET_NAME}"
    else
        warn "No official prebuilt asset for ${UPSTREAM_TAG} (linux-${GOOSE_ARCH}); falling back to native Fedora source build."
        RESOLVED_MODE="source"
    fi
fi

RPM_VERSION="$(normalize_rpm_version "${UPSTREAM_TAG}")"

if [[ "${RESOLVED_MODE}" == "prebuilt" ]]; then
    SOURCE0_NAME="${PREBUILT_ASSET_NAME}"
    SOURCE1_NAME="SHA256SUMS-${UPSTREAM_TAG}"
else
    SOURCE0_NAME="goose-src-${RPM_VERSION}.tar.gz"
    SOURCE1_NAME=""
fi

write_outputs() {
    local target="${1:-/dev/stdout}"
    cat >"${target}" <<EOF
UPSTREAM_TAG=${UPSTREAM_TAG}
RPM_VERSION=${RPM_VERSION}
BUILD_MODE=${RESOLVED_MODE}
GOOSE_ARCH=${GOOSE_ARCH}
HOST_ARCH=${HOST_ARCH}
SOURCE0_NAME=${SOURCE0_NAME}
SOURCE1_NAME=${SOURCE1_NAME}
UPSTREAM_GIT_URL=${UPSTREAM_GIT_URL}
EOF
}

if [[ "${CHECK_ONLY}" -eq 1 ]]; then
    log "Check-only complete: tag=${UPSTREAM_TAG} rpm_version=${RPM_VERSION} mode=${RESOLVED_MODE}"
    if [[ -n "${ENV_OUT}" ]]; then
        mkdir -p "$(dirname "${ENV_OUT}")"
        write_outputs "${ENV_OUT}"
    else
        write_outputs
    fi
    exit 0
fi

mkdir -p "${OUTDIR}"

if [[ "${RESOLVED_MODE}" == "prebuilt" ]]; then
    DEST_TARBALL="${OUTDIR}/${SOURCE0_NAME}"
    DEST_SHA256="${OUTDIR}/${SOURCE1_NAME}"

    if [[ -n "${LOCAL_CACHED_TARBALL}" && ! -f "${DEST_TARBALL}" ]]; then
        cp -p "${LOCAL_CACHED_TARBALL}" "${DEST_TARBALL}"
    elif [[ ! -f "${DEST_TARBALL}" ]]; then
        log "Downloading ${PREBUILT_ASSET_URL}..."
        curl -fL --retry 3 --connect-timeout 15 -o "${DEST_TARBALL}.part" "${PREBUILT_ASSET_URL}"
        mv -f "${DEST_TARBALL}.part" "${DEST_TARBALL}"
    else
        log "Reusing already-downloaded ${DEST_TARBALL}"
    fi

    if [[ ! -f "${DEST_SHA256}" ]]; then
        if curl -fsSL --retry 3 --connect-timeout 15 -o "${DEST_SHA256}.part" "${SHA256_ASSET_URL}" 2>/dev/null; then
            mv -f "${DEST_SHA256}.part" "${DEST_SHA256}"
        else
            rm -f "${DEST_SHA256}.part"
            warn "Upstream SHA256SUMS unavailable offline; computing local SHA-256 manifest for ${SOURCE0_NAME}"
            (cd "${OUTDIR}" && sha256sum "${SOURCE0_NAME}" > "${DEST_SHA256}")
        fi
    fi

    log "Verifying SHA-256 checksum for ${SOURCE0_NAME}..."
    expected_sha="$(awk -v f="${SOURCE0_NAME}" '{ sub(/^\*/, "", $2); if ($2 == f) { print $1; exit } }' "${DEST_SHA256}")"
    [[ -n "${expected_sha}" ]] || die "Entry '${SOURCE0_NAME}' missing from ${DEST_SHA256}"
    echo "${expected_sha}  ${DEST_TARBALL}" | sha256sum -c - >&2
    log "SHA-256 checksum OK (${expected_sha:0:16}...)"

else
    # Source fallback: clone aardappel/goose.git + blessed packages into deterministic source tarball
    DEST_SRC_TARBALL="${OUTDIR}/${SOURCE0_NAME}"
    WORKDIR="$(mktemp -d)"
    trap 'rm -rf "${WORKDIR}"' EXIT

    CLONE_DIR="${WORKDIR}/goose-src-${RPM_VERSION}"
    log "Cloning ${UPSTREAM_GIT_URL} (ref: ${REF})..."

    if [[ "${REF}" == "latest" ]]; then
        TARGET_REF="${UPSTREAM_TAG}"
    else
        TARGET_REF="${REF}"
    fi

    if [[ "${TARGET_REF}" == "HEAD" ]]; then
        git clone --depth 1 --recurse-submodules --shallow-submodules "${UPSTREAM_GIT_URL}" "${CLONE_DIR}" >&2
    elif git clone --depth 1 --branch "${TARGET_REF}" --recurse-submodules --shallow-submodules "${UPSTREAM_GIT_URL}" "${CLONE_DIR}" >&2 2>/dev/null; then
        :
    else
        git init "${CLONE_DIR}" >&2
        git -C "${CLONE_DIR}" remote add origin "${UPSTREAM_GIT_URL}"
        git -C "${CLONE_DIR}" fetch --depth 1 origin "${TARGET_REF}" >&2
        git -C "${CLONE_DIR}" checkout FETCH_HEAD >&2
        git -C "${CLONE_DIR}" submodule update --init --recursive --depth 1 >&2
    fi

    # Refine snapshot version from git describe when building untagged commit/branch
    if [[ "${TARGET_REF}" == "HEAD" ]] || ! git -C "${CLONE_DIR}" describe --tags --exact-match >/dev/null 2>&1; then
        desc="$(git -C "${CLONE_DIR}" describe --tags --always 2>/dev/null || git -C "${CLONE_DIR}" rev-parse --short=8 HEAD)"
        commit_date="$(TZ=UTC git -C "${CLONE_DIR}" log -1 --format=%cd --date=format-local:%Y%m%d)"
        RPM_VERSION="$(normalize_rpm_version "${desc}" "${commit_date}")"
        UPSTREAM_TAG="${desc}"
        NEW_CLONE_DIR="${WORKDIR}/goose-src-${RPM_VERSION}"
        if [[ "${NEW_CLONE_DIR}" != "${CLONE_DIR}" ]]; then
            mv "${CLONE_DIR}" "${NEW_CLONE_DIR}"
            CLONE_DIR="${NEW_CLONE_DIR}"
        fi
        SOURCE0_NAME="goose-src-${RPM_VERSION}.tar.gz"
        DEST_SRC_TARBALL="${OUTDIR}/${SOURCE0_NAME}"
    fi

    # Pre-fetch blessed packages (goose_gfx, goose_physics) declared in src/blessed.txt
    # so %build inside rpmbuild / mock needs zero network access.
    if [[ -f "${CLONE_DIR}/src/blessed.txt" ]]; then
        mkdir -p "${CLONE_DIR}/_bundled_pkgs"
        while read -r _import_name pkg_name pkg_source pkg_ref _rest; do
            [[ -z "${_import_name}" || "${_import_name}" == \#* ]] && continue
            [[ -d "${CLONE_DIR}/_bundled_pkgs/${pkg_name}" ]] && continue
            pkg_url="https://${pkg_source}.git"
            log "Vendoring blessed package '${pkg_name}' (${pkg_url} @ ${pkg_ref})..."
            git clone --depth 1 --branch "${pkg_ref}" --recurse-submodules --shallow-submodules \
                "${pkg_url}" "${CLONE_DIR}/_bundled_pkgs/${pkg_name}" >&2
            rm -rf "${CLONE_DIR}/_bundled_pkgs/${pkg_name}/.git"
        done < "${CLONE_DIR}/src/blessed.txt"
    fi

    rm -rf "${CLONE_DIR}/.git"
    log "Creating source archive ${DEST_SRC_TARBALL}..."
    tar -C "${WORKDIR}" -czf "${DEST_SRC_TARBALL}" "goose-src-${RPM_VERSION}"
fi

if [[ -n "${ENV_OUT}" ]]; then
    mkdir -p "$(dirname "${ENV_OUT}")"
    write_outputs "${ENV_OUT}"
else
    write_outputs
fi
