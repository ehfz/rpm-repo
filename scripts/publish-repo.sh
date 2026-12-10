#!/usr/bin/env bash
# publish-repo.sh — Assemble DNF repository tree, metadata, .repo config, and site
# Repository: git@github.com:ehfz/rpm-repo.git
# Maintainer: Safwan Ehfaz Saad (Knoah) <noreply@anrix.org>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

RPM_DIRS=()
SITE_DIR="${REPO_ROOT}/public"
BASE_URL="https://ehfz.github.io/rpm-repo"
REPO_ID="ehfz-rpm-repo"
DEFAULT_DIST="fc45"
GPG_KEY_NAME="${GPG_KEY_NAME:-}"

usage() {
    cat <<'EOF'
Usage: ./scripts/publish-repo.sh [options]

Organize built .rpm and .src.rpm packages by Fedora release (e.g. fc45) and
architecture (x86_64, aarch64, SRPMS), optionally sign packages and repodata
with GPG, index metadata with createrepo_c, and generate the DNF .repo file and
static index.html site.

Options:
  --rpm-dir <dir>      Input directory scanned recursively for *.rpm (repeatable)
  --site-dir <dir>     Output repository site directory (default: ./public)
  --base-url <url>     Public base URL (default: https://ehfz.github.io/rpm-repo)
  --default-dist <fcN> Default Fedora dist directory if filename lacks .fcN (default: fc45)
  --gpg-key <id>       GPG key ID/email for rpmsign and repomd.xml.asc signing
  -h, --help           Show this help message
EOF
}

log()  { printf '[publish-repo] %s\n' "$*"; }
warn() { printf '[publish-repo] WARNING: %s\n' "$*" >&2; }
die()  { printf '[publish-repo] ERROR: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
    case "$1" in
        --rpm-dir)      RPM_DIRS+=("${2:?--rpm-dir requires a path}"); shift 2 ;;
        --site-dir)     SITE_DIR="${2:?--site-dir requires a path}"; shift 2 ;;
        --base-url)     BASE_URL="${2:?--base-url requires a URL}"; shift 2 ;;
        --default-dist) DEFAULT_DIST="${2:?--default-dist requires value}"; shift 2 ;;
        --gpg-key)      GPG_KEY_NAME="${2:?--gpg-key requires key ID}"; shift 2 ;;
        -h|--help)      usage; exit 0 ;;
        *)              die "Unknown option: $1" ;;
    esac
done

BASE_URL="${BASE_URL%/}"
if [[ "${#RPM_DIRS[@]}" -eq 0 ]]; then
    RPM_DIRS=("${REPO_ROOT}/dist")
fi

if ! command -v createrepo_c >/dev/null 2>&1; then
    die "'createrepo_c' is required to generate DNF metadata. Install with: sudo dnf install -y createrepo_c"
fi

mkdir -p "${SITE_DIR}"
: > "${SITE_DIR}/.nojekyll"

# Optional GPG import from environment (used in GitHub Actions if GPG_PRIVATE_KEY secret is set)
GPG_ENABLED=0
if [[ -n "${GPG_PRIVATE_KEY:-}" ]]; then
    log "Importing GPG private key from environment..."
    gpg --batch --import <<<"${GPG_PRIVATE_KEY}"
    if [[ -z "${GPG_KEY_NAME}" ]]; then
        GPG_KEY_NAME="$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/ {print $10; exit}')"
    fi
fi

if [[ -n "${GPG_KEY_NAME}" ]]; then
    if command -v rpmsign >/dev/null 2>&1; then
        GPG_ENABLED=1
        gpg --armor --export "${GPG_KEY_NAME}" > "${SITE_DIR}/RPM-GPG-KEY-ehfz.asc"
        log "Exported public GPG key to ${SITE_DIR}/RPM-GPG-KEY-ehfz.asc"
    else
        warn "GPG key specified, but 'rpmsign' (rpm-sign) is not installed; skipping GPG signing."
    fi
fi

# Collect and route RPM packages into <site>/fc<ver>/{x86_64,aarch64,SRPMS}
TMP_WORK="$(mktemp -d)"
chmod 0700 "${TMP_WORK}"
STAGING_NOARCH="${TMP_WORK}/noarch"
mkdir -p "${STAGING_NOARCH}"
trap 'rm -rf "${TMP_WORK}"' EXIT

declare -A SEEN_DISTS=()
declare -A SEEN_DIST_ARCHS=()
TOTAL_RPMS=0

for src_dir in "${RPM_DIRS[@]}"; do
    [[ -d "${src_dir}" ]] || continue
    while IFS= read -r -d '' rpm_path; do
        fname="$(basename "${rpm_path}")"

        # Detect Fedora dist tag (.fc45.) from RPM filename
        if [[ "${fname}" =~ \.(fc[0-9]+)\. ]]; then
            dist_dir="${BASH_REMATCH[1]}"
        else
            dist_dir="${DEFAULT_DIST}"
        fi
        SEEN_DISTS["${dist_dir}"]=1

        if [[ "${fname}" == *.src.rpm ]]; then
            dest="${SITE_DIR}/${dist_dir}/SRPMS"
            mkdir -p "${dest}"
            cp -pf "${rpm_path}" "${dest}/${fname}"
            TOTAL_RPMS=$((TOTAL_RPMS + 1))
        elif [[ "${fname}" == *.noarch.rpm ]]; then
            mkdir -p "${STAGING_NOARCH}/${dist_dir}"
            cp -pf "${rpm_path}" "${STAGING_NOARCH}/${dist_dir}/${fname}"
            TOTAL_RPMS=$((TOTAL_RPMS + 1))
        elif [[ "${fname}" =~ \.([A-Za-z0-9_]+)\.rpm$ ]]; then
            arch="${BASH_REMATCH[1]}"
            dest="${SITE_DIR}/${dist_dir}/${arch}"
            mkdir -p "${dest}"
            cp -pf "${rpm_path}" "${dest}/${fname}"
            SEEN_DIST_ARCHS["${dist_dir}:${arch}"]=1
            TOTAL_RPMS=$((TOTAL_RPMS + 1))
        fi
    done < <(find "${src_dir}" -type f -name '*.rpm' -print0)
done

# Ensure at least fc45/x86_64 and fc45/SRPMS exist even on an initial empty index run
if [[ "${#SEEN_DISTS[@]}" -eq 0 ]]; then
    SEEN_DISTS["${DEFAULT_DIST}"]=1
fi

for dist_dir in "${!SEEN_DISTS[@]}"; do
    has_arch=0
    for key in "${!SEEN_DIST_ARCHS[@]}"; do
        if [[ "${key}" == "${dist_dir}:"* ]]; then
            has_arch=1
            break
        fi
    done
    if [[ "${has_arch}" -eq 0 ]]; then
        mkdir -p "${SITE_DIR}/${dist_dir}/x86_64"
        SEEN_DIST_ARCHS["${dist_dir}:x86_64"]=1
    fi
    mkdir -p "${SITE_DIR}/${dist_dir}/SRPMS"

    # Place noarch RPMs into each binary $basearch repo so single-baseurl DNF installs them
    if [[ -d "${STAGING_NOARCH}/${dist_dir}" ]]; then
        for key in "${!SEEN_DIST_ARCHS[@]}"; do
            [[ "${key}" == "${dist_dir}:"* ]] || continue
            arch="${key#${dist_dir}:}"
            cp -pf "${STAGING_NOARCH}/${dist_dir}"/*.noarch.rpm "${SITE_DIR}/${dist_dir}/${arch}/" 2>/dev/null || true
        done
    fi
done

# Sign RPMs if GPG is active (compatible with Fedora 45 RPM 6.1 %__gpg_sign_cmd)
GPG_PASSFILE=""
if [[ "${GPG_ENABLED}" -eq 1 ]]; then
    log "Signing RPM packages with key ${GPG_KEY_NAME}..."
    if [[ -n "${GPG_PASSPHRASE:-}" ]]; then
        GPG_PASSFILE="${TMP_WORK}/gpg-pass"
        (umask 077 && printf '%s' "${GPG_PASSPHRASE}" > "${GPG_PASSFILE}")
    fi
    while IFS= read -r -d '' pkg_file; do
        if [[ -n "${GPG_PASSFILE}" ]]; then
            rpmsign \
                --define "_gpg_name ${GPG_KEY_NAME}" \
                --define "_gpg_sign_cmd_extra_args --batch --yes --pinentry-mode loopback --passphrase-file ${GPG_PASSFILE}" \
                --addsign "${pkg_file}"
        else
            rpmsign \
                --define "_gpg_name ${GPG_KEY_NAME}" \
                --define "_gpg_sign_cmd_extra_args --batch --yes" \
                --addsign "${pkg_file}"
        fi
    done < <(find "${SITE_DIR}" -type f -name '*.rpm' -print0)
fi

# Run createrepo_c across all dist/arch and dist/SRPMS directories
for dist_dir in "${!SEEN_DISTS[@]}"; do
    for sub in "${SITE_DIR}/${dist_dir}"/*/; do
        [[ -d "${sub}" ]] || continue
        log "Indexing DNF repodata in ${sub#${SITE_DIR}/}..."
        createrepo_c --update "${sub}"
        if [[ "${GPG_ENABLED}" -eq 1 && -f "${sub}/repodata/repomd.xml" ]]; then
            rm -f "${sub}/repodata/repomd.xml.asc"
            if [[ -n "${GPG_PASSFILE}" ]]; then
                gpg --batch --yes --pinentry-mode loopback --passphrase-file "${GPG_PASSFILE}" \
                    --local-user "${GPG_KEY_NAME}" --detach-sign --armor "${sub}/repodata/repomd.xml"
            else
                gpg --batch --yes --local-user "${GPG_KEY_NAME}" --detach-sign --armor "${sub}/repodata/repomd.xml"
            fi
        fi
    done
done
[[ -n "${GPG_PASSFILE}" ]] && rm -f "${GPG_PASSFILE}"

# Write DNF .repo configuration file
REPO_FILE="${SITE_DIR}/${REPO_ID}.repo"
if [[ "${GPG_ENABLED}" -eq 1 ]]; then
    GPG_BLOCK="gpgcheck=1
repo_gpgcheck=1
gpgkey=${BASE_URL}/RPM-GPG-KEY-ehfz.asc"
else
    GPG_BLOCK="gpgcheck=0
repo_gpgcheck=0"
fi

cat > "${REPO_FILE}" <<EOF
[${REPO_ID}]
name=Safwan Ehfaz Saad (Knoah) Fedora \$releasever RPM Repository - \$basearch
baseurl=${BASE_URL}/fc\$releasever/\$basearch/
enabled=1
${GPG_BLOCK}
metadata_expire=6h

[${REPO_ID}-source]
name=Safwan Ehfaz Saad (Knoah) Fedora \$releasever RPM Repository - SRPMS
baseurl=${BASE_URL}/fc\$releasever/SRPMS/
enabled=0
${GPG_BLOCK}
metadata_expire=6h
EOF

log "Generated ${REPO_FILE}"

# Render static landing page index.html
TPL_FILE="${REPO_ROOT}/site/index.html.tpl"
python3 - "${SITE_DIR}" "${TPL_FILE}" "${BASE_URL}" "${REPO_ID}" "${GPG_ENABLED}" <<'PY'
import datetime, hashlib, html, os, pathlib, sys

site_dir = pathlib.Path(sys.argv[1])
tpl_path = pathlib.Path(sys.argv[2])
base_url, repo_id, gpg_enabled = sys.argv[3], sys.argv[4], sys.argv[5] == "1"

rows = []
seen_rel = set()
for rpm_file in sorted(site_dir.rglob("*.rpm")):
    rel = rpm_file.relative_to(site_dir).as_posix()
    if rel in seen_rel:
        continue
    seen_rel.add(rel)
    parts = rel.split("/")
    dist = parts[0] if len(parts) > 1 else "fc45"
    repo_arch = parts[1] if len(parts) > 2 else "x86_64"
    size_mb = rpm_file.stat().st_size / (1024 * 1024)
    sha256 = hashlib.sha256(rpm_file.read_bytes()).hexdigest()[:16]
    rows.append(
        f"<tr>"
        f"<td><code>{html.escape(dist)}</code></td>"
        f"<td><code>{html.escape(repo_arch)}</code></td>"
        f"<td><a href=\"{html.escape(rel)}\"><code>{html.escape(rpm_file.name)}</code></a></td>"
        f"<td>{size_mb:.2f} MiB</td>"
        f"<td><code>{sha256}…</code></td>"
        f"</tr>"
    )

if not rows:
    table_rows = '<tr><td colspan="5"><em>No RPM packages indexed yet — run the GitHub workflow or ./build-rpm.sh --publish-local.</em></td></tr>'
else:
    table_rows = "\n".join(rows)

updated_utc = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
gpg_badge = "GPG Signed (RPM-GPG-KEY-ehfz.asc)" if gpg_enabled else "Unsigned (configure GPG_PRIVATE_KEY secret to enable signing)"

if tpl_path.is_file():
    tpl = tpl_path.read_text(encoding="utf-8")
    rendered = (
        tpl.replace("{{BASE_URL}}", base_url)
           .replace("{{REPO_ID}}", repo_id)
           .replace("{{PACKAGE_ROWS}}", table_rows)
           .replace("{{UPDATED_UTC}}", updated_utc)
           .replace("{{GPG_STATUS}}", gpg_badge)
    )
    (site_dir / "index.html").write_text(rendered, encoding="utf-8")
PY

log "Repository site ready at ${SITE_DIR} (${TOTAL_RPMS} package file(s) processed)."
