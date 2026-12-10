# `ehfz/rpm-repo` — Fedora 45 (`fc45`) RPM Repository

Automated Fedora 45 (`fc45`) RPM packaging, build tooling, and GitHub Pages DNF repository maintained by **Safwan Ehfaz Saad (Knoah)** (`<noreply@anrix.org>`).

- **Git SSH Remote**: `git@github.com:ehfz/rpm-repo.git`
- **DNF Repo Site**: `https://ehfz.github.io/rpm-repo/`
- **GitHub Releases**: `https://github.com/ehfz/rpm-repo/releases`

---

## Install from DNF Repository (Fedora 45 / DNF5)

```bash
sudo dnf config-manager addrepo --from-repofile=https://ehfz.github.io/rpm-repo/ehfz-rpm-repo.repo
sudo dnf install goose-lang goose-lang-doc
```

Or via `curl` (compatible with both DNF4 and DNF5):

```bash
sudo curl -fsSL https://ehfz.github.io/rpm-repo/ehfz-rpm-repo.repo -o /etc/yum.repos.d/ehfz-rpm-repo.repo
sudo dnf install goose-lang
```

---

## Subprojects

| Subproject | Upstream | Package(s) | Description |
|---|---|---|---|
| [`goose-lang/`](./goose-lang/) | [`aardappel/goose`](https://github.com/aardappel/goose) | `goose-lang`, `goose-lang-doc` | The Goose memory-safe systems programming language compiler, TinyCC JIT, stdlib, builtin `gfx`/`audio`/`ui`/`physics` modules, man page, and shell completions |

---

## Local Fedora 45 Build Usage

Build all subprojects (or a single subproject like `goose-lang`):

```bash
# Build goose-lang (grabs & SHA-256 verifies latest official release, falling back to git source build)
./build-rpm.sh goose-lang

# Automatically install missing rpm-build / glibc-devel dependencies first
./build-rpm.sh goose-lang --install-deps

# Force a custom native CMake + GCC C++20 source build on Fedora 45 from aardappel/goose.git
./build-rpm.sh goose-lang --from-source --install-deps

# Build RPMs and generate a local DNF repo index + static site under ./public
./build-rpm.sh goose-lang --publish-local
```

Built packages are written to `dist/fc45/{x86_64,noarch,SRPMS}/`.

---

## Repository Structure

```text
.
├── build-rpm.sh                         # Root dispatcher for all subprojects
├── scripts/
│   └── publish-repo.sh                  # Runs createrepo_c, optional GPG signing, .repo & HTML site generation
├── site/
│   └── index.html.tpl                   # Static landing page template for GitHub Pages
├── goose-lang/                          # Subproject: Goose Programming Language
│   ├── goose-lang.spec                  # Fedora 45 RPM spec (prebuilt-first + --with from_source)
│   ├── resolve-latest.sh                # Upstream GitHub Release / git ls-remote resolver & SHA-256 verifier
│   ├── build-rpm.sh                     # Standalone Fedora 45 RPM builder for goose-lang
│   └── README.md                        # Subproject documentation
└── .github/
    └── workflows/
        ├── goose-lang.yml               # Daily + manual Fedora 45 CI build & GitHub Release publisher
        └── publish-dnf-repo.yml         # Reusable GitHub Pages DNF repository indexer & deployer
```

### Adding Another Subproject Later

Create `<new-pkg>/build-rpm.sh` and `<new-pkg>/<new-pkg>.spec`, plus a workflow `.github/workflows/<new-pkg>.yml` that publishes a GitHub Release tagged `<new-pkg>-v<ver>-<rel>.fc45` and calls `uses: ./.github/workflows/publish-dnf-repo.yml`. The Pages publisher aggregates `.rpm` assets across all GitHub Releases in `ehfz/rpm-repo` automatically.

---

## GitHub Setup & Manual SSH Push

1. Create an empty repository named **`rpm-repo`** under [`github.com/ehfz`](https://github.com/new) (without initializing a README/license on GitHub).
2. Push manually over SSH:
   ```bash
   git push -u origin main
   ```
3. In **Settings → Pages** on GitHub, set **Build and deployment → Source** to **GitHub Actions**.
4. *(Optional GPG Signing)* Add repository secrets `GPG_PRIVATE_KEY` (ASCII-armored secret key) and `GPG_PASSPHRASE` (if encrypted). `publish-repo.sh` will automatically sign all `.rpm`s and `repomd.xml`, export `RPM-GPG-KEY-ehfz.asc`, and switch `gpgcheck=1` in `ehfz-rpm-repo.repo`.
