#!/usr/bin/env bash
# build-rpm.sh — Fedora 45 (fc45) RPM builder for Goose Programming Language
# Subproject: goose-lang (part of ehfz/rpm-repo)
# Maintainer: Safwan Ehfaz Saad (Knoah) <noreply@anrix.org>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

MODE="auto"            # auto (prebuilt first -> source fallback) | prebuilt | source
REF="latest"           # latest | v2026.6 | HEAD | <tag/sha>
PKG_REL="1"
BUILD_STAGE="-ba"      # -ba (RPM+SRPM) | -bb (binary only) | -bs (SRPM only)
TOPDIR="${SCRIPT_DIR}/build/rpmbuild"
DIST_TAG="$(rpm -E '%{?dist}' 2>/dev/null || echo '.fc45')"
FEDORA_VER="${DIST_TAG#.}"
[[ -z "${FEDORA_VER}" || "${FEDORA_VER}" == "%"* ]] && FEDORA_VER="fc45"
OUTDIR="${REPO_ROOT}/dist/${FEDORA_VER}"
INSTALL_DEPS=0
CLEAN_BUILD=0

usage() {
    cat <<'EOF'
Usage: ./goose-lang/build-rpm.sh [options]

Build Fedora 45 (fc45) binary and source RPMs for the Goose programming language
(https://github.com/aardappel/goose.git).

By default (--mode auto), fetches and SHA-256 verifies the latest official
linux-x64 release archive from upstream, falling back automatically to compiling
from aardappel/goose.git source with CMake if no prebuilt asset exists.

Options:
  --mode <auto|prebuilt|source>  Build mode (default: auto)
  --from-source                  Alias for --mode source
  --prebuilt                     Alias for --mode prebuilt
  --ref <latest|tag|branch|sha>  Upstream tag or git ref (default: latest)
  --release <N>                  RPM package release number (default: 1)
  --binary-only                  Build binary RPMs only (rpmbuild -bb)
  --srpm-only                    Build source RPM only (rpmbuild -bs)
  --topdir <dir>                 Custom rpmbuild _topdir
  --outdir <dir>                 Output directory for built RPMs (default: ../dist/fc45)
  --install-deps                 Install missing rpm-build / BuildRequires via sudo dnf
  --clean                        Wipe previous rpmbuild tree before building
  -h, --help                     Show this help message
EOF
}

log()  { printf '[goose-lang/build-rpm] %s\n' "$*"; }
warn() { printf '[goose-lang/build-rpm] WARNING: %s\n' "$*" >&2; }
die()  { printf '[goose-lang/build-rpm] ERROR: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)         MODE="${2:?--mode requires an argument}"; shift 2 ;;
        --from-source)  MODE="source"; shift ;;
        --prebuilt)     MODE="prebuilt"; shift ;;
        --ref)          REF="${2:?--ref requires an argument}"; shift 2 ;;
        --release)      PKG_REL="${2:?--release requires a number}"; shift 2 ;;
        --binary-only)  BUILD_STAGE="-bb"; shift ;;
        --srpm-only)    BUILD_STAGE="-bs"; shift ;;
        --topdir)       TOPDIR="${2:?--topdir requires a path}"; shift 2 ;;
        --outdir)       OUTDIR="${2:?--outdir requires a path}"; shift 2 ;;
        --install-deps) INSTALL_DEPS=1; shift ;;
        --clean)        CLEAN_BUILD=1; shift ;;
        -h|--help)      usage; exit 0 ;;
        *)              die "Unknown option: $1 (try --help)" ;;
    esac
done

if [[ "${CLEAN_BUILD}" -eq 1 ]]; then
    log "Cleaning ${TOPDIR}..."
    rm -rf "${TOPDIR}"
fi

mkdir -p "${TOPDIR}"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} "${OUTDIR}"

# Step 1: Resolve latest upstream tag/version & download verified sources
META_ENV="${TOPDIR}/resolved.env"
"${SCRIPT_DIR}/resolve-latest.sh" \
    --mode "${MODE}" \
    --ref "${REF}" \
    --outdir "${TOPDIR}/SOURCES" \
    --env-out "${META_ENV}"

# shellcheck disable=SC1090
source "${META_ENV}"

log "Resolved upstream=${UPSTREAM_TAG} -> goose-lang-${RPM_VERSION}-${PKG_REL}${DIST_TAG} (mode=${BUILD_MODE})"

# Step 2: Prepare spec file in SPECS/ with accurate literal %changelog entry
SPEC_SRC="${SCRIPT_DIR}/goose-lang.spec"
SPEC_DST="${TOPDIR}/SPECS/goose-lang.spec"
cp -p "${SPEC_SRC}" "${SPEC_DST}"

if ! grep -qF -- "- ${RPM_VERSION}-${PKG_REL}" "${SPEC_DST}"; then
    CHANGELOG_DATE="$(LC_ALL=C date '+%a %b %d %Y')"
    python3 - "${SPEC_DST}" "${CHANGELOG_DATE}" "${RPM_VERSION}" "${PKG_REL}" "${UPSTREAM_TAG}" "${BUILD_MODE}" <<'PY'
import pathlib, sys

spec_path = pathlib.Path(sys.argv[1])
date_str, ver, rel, tag, mode = sys.argv[2:7]
entry = (
    f"* {date_str} Safwan Ehfaz Saad (Knoah) <noreply@anrix.org> - {ver}-{rel}\n"
    f"- Automated Fedora RPM build for Goose {tag} ({mode} mode)\n\n"
)
text = spec_path.read_text(encoding="utf-8")
marker = "%changelog\n"
if marker in text:
    text = text.replace(marker, marker + entry, 1)
    spec_path.write_text(text, encoding="utf-8")
PY
fi

# Step 3: Check rpmbuild & dependencies on Fedora 45
if ! command -v rpmbuild >/dev/null 2>&1; then
    if [[ "${INSTALL_DEPS}" -eq 1 ]]; then
        log "Installing rpm-build and dnf-plugins-core via dnf..."
        if [[ "$(id -u)" -eq 0 ]]; then
            dnf install -y rpm-build glibc-devel dnf-plugins-core
        else
            sudo dnf install -y rpm-build glibc-devel dnf-plugins-core
        fi
    else
        die "'rpmbuild' is not installed. Install it with:
    sudo dnf install -y rpm-build glibc-devel
or re-run this script with --install-deps."
    fi
fi

RPMBUILD_ARGS=(
    "${BUILD_STAGE}"
    -D "_topdir ${TOPDIR}"
    -D "upstream_tag ${UPSTREAM_TAG}"
    -D "rpm_ver ${RPM_VERSION}"
    -D "pkg_rel ${PKG_REL}"
)

if [[ "${BUILD_MODE}" == "source" ]]; then
    RPMBUILD_ARGS+=(--with from_source)
    if [[ "${INSTALL_DEPS}" -eq 1 ]]; then
        log "Installing source build dependencies via dnf builddep..."
        if [[ "$(id -u)" -eq 0 ]]; then
            dnf builddep -y --with from_source "${SPEC_DST}"
        else
            sudo dnf builddep -y --with from_source "${SPEC_DST}"
        fi
    fi
fi

# Step 4: Run rpmbuild
log "Running rpmbuild ${BUILD_STAGE}..."
rpmbuild "${RPMBUILD_ARGS[@]}" "${SPEC_DST}"

# Step 5: Collect built RPMs & SRPMs into OUTDIR
mkdir -p "${OUTDIR}/x86_64" "${OUTDIR}/aarch64" "${OUTDIR}/noarch" "${OUTDIR}/SRPMS"
COPIED_FILES=()

while IFS= read -r -d '' rpm_file; do
    arch_dir="$(basename "$(dirname "${rpm_file}")")"
    mkdir -p "${OUTDIR}/${arch_dir}"
    cp -pf "${rpm_file}" "${OUTDIR}/${arch_dir}/"
    COPIED_FILES+=("${OUTDIR}/${arch_dir}/$(basename "${rpm_file}")")
done < <(find "${TOPDIR}/RPMS" -type f -name '*.rpm' -print0)

while IFS= read -r -d '' srpm_file; do
    cp -pf "${srpm_file}" "${OUTDIR}/SRPMS/"
    COPIED_FILES+=("${OUTDIR}/SRPMS/$(basename "${srpm_file}")")
done < <(find "${TOPDIR}/SRPMS" -type f -name '*.src.rpm' -print0)

# Clean up empty arch dirs
rmdir "${OUTDIR}/x86_64" "${OUTDIR}/aarch64" "${OUTDIR}/noarch" "${OUTDIR}/SRPMS" 2>/dev/null || true

log "Build succeeded! Artifacts written to ${OUTDIR}:"
for f in "${COPIED_FILES[@]}"; do
    printf '  - %s\n' "${f}"
done
