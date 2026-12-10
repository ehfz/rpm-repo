# `goose-lang` — Fedora 45 (`fc45`) RPM Subproject

Fedora 45 RPM packaging for [**The Goose Programming Language**](https://github.com/aardappel/goose) (`https://github.com/aardappel/goose.git`), maintained by **Safwan Ehfaz Saad (Knoah)** (`<noreply@anrix.org>`) as part of `ehfz/rpm-repo`.

## Build Strategy (`auto` = Prebuilt-First with Git Source Fallback)

1. **Prebuilt First (Default)**:
   - `resolve-latest.sh` queries GitHub Releases and `git ls-remote --tags https://github.com/aardappel/goose.git` for the latest release tag (e.g., `v2026.6`).
   - Downloads `goose-<tag>-linux-x64.tar.gz` and `SHA256SUMS`, verifying the archive's SHA-256 both before `rpmbuild` and inside `%prep`.
   - If the host is offline, automatically checks for a cached `goose-v*-linux-x64.tar.gz` archive locally.
2. **Automatic Native Source Fallback (`--from-source` / `--with from_source`)**:
   - Triggered automatically whenever an upstream tag/commit or target architecture (`aarch64`) has no prebuilt Linux tarball, or explicitly via `--from-source`.
   - Clones `https://github.com/aardappel/goose.git`, pre-vendors the blessed native packages (`goose_gfx`, `goose_physics`) declared in `src/blessed.txt` so `%build` requires no network access, and compiles natively on Fedora 45 with CMake (`-DGOOSE_BUILTIN_LIBS=all`), Ninja, and GCC C++20.

## Installed Filesystem Layout

| Path | Package | Purpose |
|---|---|---|
| `/usr/bin/goose` | `goose-lang` | Relative symlink (`../lib64/goose/goose`) |
| `/usr/lib64/goose/goose` | `goose-lang` | Compiler, JIT runner, builder, formatter, and LSP executable |
| `/usr/lib64/goose/stdlib/` | `goose-lang` | Goose standard library modules |
| `/usr/lib64/goose/tcclib/` | `goose-lang` | TinyCC in-process JIT headers & `libtcc1.a` / `runmain.o` |
| `/usr/lib64/goose/pkg/` | `goose-lang` | Built-in `gfx`, `audio`, `ui`, and `physics` modules + static `.a` link closures |
| `/usr/share/man/man1/goose.1.gz` | `goose-lang` | Manual page (`man goose`) |
| `/usr/share/bash-completion/completions/goose` | `goose-lang` | Bash tab completion |
| `/usr/share/zsh/site-functions/_goose` | `goose-lang` | Zsh tab completion |
| `/usr/share/fish/vendor_completions.d/goose.fish` | `goose-lang` | Fish tab completion |
| `/usr/share/goose/{docs,samples,vscode}` | `goose-lang-doc` | Language specification, reference manuals, 35+ sample programs, and VS Code `.vsix` |

## Commands

```bash
# Build latest release RPM + SRPM on Fedora 45
./build-rpm.sh

# Pin a specific upstream tag or commit
./build-rpm.sh --ref v2026.6

# Force native Fedora 45 compilation from aardappel/goose.git
./build-rpm.sh --from-source --install-deps

# Check latest upstream tag & resolved mode without downloading
./resolve-latest.sh --check-only
```
