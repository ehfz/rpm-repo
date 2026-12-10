# Fedora 45+ RPM spec for the Goose Programming Language (aardappel/goose)
# Subproject: goose-lang (part of ehfz/rpm-repo)
# Maintainer: Safwan Ehfaz Saad (Knoah) <noreply@anrix.org>
#
# Build modes:
#   Default (prebuilt official release, SHA-256 verified):
#     rpmbuild -ba goose-lang.spec -D "upstream_tag v2026.6" -D "rpm_ver 2026.6"
#   Fallback / custom native Fedora 45 source build:
#     rpmbuild -ba --with from_source goose-lang.spec -D "upstream_tag v2026.6" -D "rpm_ver 2026.6"

%bcond_with from_source

# Preserve static link closures (libtcc1.a, libSDL3.a, libgoose_*.a, libbox3d.a)
# and avoid empty debugsourcefiles errors when packaging prebuilt release binaries.
%global debug_package %{nil}
%global __brp_strip_static_archive %{nil}

%{!?upstream_tag: %global upstream_tag v2026.6}
%{!?rpm_ver: %global rpm_ver 2026.6}
%{!?pkg_rel: %global pkg_rel 1}

%ifarch x86_64
%global goose_arch x64
%endif
%ifarch aarch64
%global goose_arch arm64
%endif

Name:           goose-lang
Version:        %{rpm_ver}
Release:        %{pkg_rel}%{?dist}
Summary:        Memory-safe systems programming language with inline data stacks
Packager:       Safwan Ehfaz Saad (Knoah) <noreply@anrix.org>

# Goose compiler, stdlib, builtin gfx & physics wrappers: Apache-2.0
# Vendored TinyCC in-process JIT backend: LGPL-2.1-or-later
# Bundled SDL3 static archive: Zlib
# Bundled Nuklear & Box3D static archives: MIT
License:        Apache-2.0 AND LGPL-2.1-or-later AND Zlib AND MIT
URL:            https://github.com/aardappel/goose

%if %{with from_source}
ExclusiveArch:  x86_64 aarch64
Source0:        goose-src-%{version}.tar.gz
%else
ExclusiveArch:  x86_64
Source0:        https://github.com/aardappel/goose/releases/download/%{upstream_tag}/goose-%{upstream_tag}-linux-%{goose_arch}.tar.gz
Source1:        https://github.com/aardappel/goose/releases/download/%{upstream_tag}/SHA256SUMS#/SHA256SUMS-%{upstream_tag}
%endif

# Needed for %check in-process TinyCC JIT smoke test
BuildRequires:  glibc-devel

%if %{with from_source}
BuildRequires:  cmake >= 3.27
BuildRequires:  gcc
BuildRequires:  gcc-c++
BuildRequires:  git-core
BuildRequires:  ninja-build
BuildRequires:  python3
# SDL3 / goose_gfx native module dependencies on Fedora 45
BuildRequires:  alsa-lib-devel
BuildRequires:  dbus-devel
BuildRequires:  libX11-devel
BuildRequires:  libXScrnSaver-devel
BuildRequires:  libXcursor-devel
BuildRequires:  libXext-devel
BuildRequires:  libXfixes-devel
BuildRequires:  libXi-devel
BuildRequires:  libXrandr-devel
BuildRequires:  libdrm-devel
BuildRequires:  libxkbcommon-devel
BuildRequires:  mesa-libEGL-devel
BuildRequires:  mesa-libGL-devel
BuildRequires:  mesa-libgbm-devel
BuildRequires:  pipewire-devel
BuildRequires:  pulseaudio-libs-devel
BuildRequires:  systemd-devel
BuildRequires:  vulkan-headers
BuildRequires:  wayland-devel
BuildRequires:  wayland-protocols-devel
%endif

# glibc-devel provides system C headers required by `goose run` (TinyCC JIT)
Requires:       glibc-devel
# gcc enables `goose build` native AOT compilation out of the box
Recommends:     gcc
Suggests:       cmake
Suggests:       git-core
Suggests:       %{name}-doc = %{version}-%{release}

# Avoid /usr/bin/goose path collision with unrelated packages named `goose`
Conflicts:      goose

%description
Goose is a memory-safe systems programming language with no heap allocator,
garbage collector, reference counting, or lifetime annotations. Dynamic values
live inline on statically assigned data stacks freed at scope exit.

The single `goose` executable provides the compiler, the embedded TinyCC
in-process runner (`goose run`), native C-backed AOT builder (`goose build`),
package fetcher, code formatter, and Language Server Protocol (`goose lsp`)
server, bundled with the standard library and built-in graphics, audio, UI,
and rigid-body physics packages.

%package        doc
Summary:        Documentation, sample programs, and editor assets for %{name}
BuildArch:      noarch
Recommends:     %{name} = %{version}-%{release}

%description    doc
Language specification, tutorial, reference manuals, 35+ complete sample
programs, and VS Code extension bundle (when packaged from upstream release)
for the Goose programming language.

%prep
%if %{with from_source}
%autosetup -n goose-src-%{version}
%else
expected_sha="$(awk -v f="goose-%{upstream_tag}-linux-%{goose_arch}.tar.gz" '
    { sub(/^\*/, "", $2); if ($2 == f) { print $1; exit } }
' "%{SOURCE1}")"
if [ -z "${expected_sha}" ]; then
    echo "ERROR: goose-%{upstream_tag}-linux-%{goose_arch}.tar.gz not found in %{SOURCE1}" >&2
    exit 1
fi
echo "${expected_sha}  %{SOURCE0}" | sha256sum -c -
%autosetup -n goose-%{upstream_tag}-linux-%{goose_arch}
%endif

%build
%if %{with from_source}
EXTRA_CMAKE_ARGS=()
if [ -d "$PWD/_bundled_pkgs/gfx" ]; then
    EXTRA_CMAKE_ARGS+=("-DFETCHCONTENT_SOURCE_DIR_GOOSE_PKG_GFX=$PWD/_bundled_pkgs/gfx")
fi
if [ -d "$PWD/_bundled_pkgs/physics" ]; then
    EXTRA_CMAKE_ARGS+=("-DFETCHCONTENT_SOURCE_DIR_GOOSE_PKG_PHYSICS=$PWD/_bundled_pkgs/physics")
fi

cmake -B _build -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DGOOSE_VERSION="%{upstream_tag}" \
    -DGOOSE_BUILTIN_LIBS=all \
    "${EXTRA_CMAKE_ARGS[@]}"

cmake --build _build --config Release --parallel

# Stage into the standalone release layout expected alongside the binary
mkdir -p _stage
if [ -f scripts/package_release.py ] && python3 scripts/package_release.py --help >/dev/null 2>&1; then
    # Attempt upstream release packager if CLI matches, otherwise stage directly
    python3 scripts/package_release.py --build-dir _build --out-dir _stage 2>/dev/null || true
fi

if [ ! -x _stage/goose ]; then
    install -pm 0755 _build/goose _stage/goose
    cp -a stdlib _stage/stdlib

    if [ -d _build/tcclib ]; then
        cp -a _build/tcclib _stage/tcclib
    elif [ -d tcclib ]; then
        cp -a tcclib _stage/tcclib
    fi

    # Stage compiled builtin packages (gfx, physics) and their static closures
    mkdir -p _stage/pkg
    if [ -d _build/pkg ]; then
        for pkg_name in gfx physics; do
            pkg_src="$(find _build/pkg -maxdepth 5 -type f -name "${pkg_name}.goose" -printf '%h\n' | head -n 1 || true)"
            if [ -n "${pkg_src}" ] && [ -d "${pkg_src}" ]; then
                mkdir -p "_stage/pkg/${pkg_name}/lib"
                cp -a "${pkg_src}/." "_stage/pkg/${pkg_name}/"
                rm -rf "_stage/pkg/${pkg_name}/.git" "_stage/pkg/${pkg_name}/third_party"
                # Collect static archives built for this package closure
                while IFS= read -r -d '' archive; do
                    cp -pn "${archive}" "_stage/pkg/${pkg_name}/lib/" || true
                done < <(find _build -type f -name '*.a' ! -name 'libtcc1.a' -print0)
                rsp_src="$(find _build -type f -path "*${pkg_name}*/link-cc.rsp" | head -n 1 || true)"
                if [ -n "${rsp_src}" ]; then
                    # Rewrite library paths inside link-cc.rsp relative to lib/
                    awk '{
                        if ($0 ~ /\.a$/) {
                            n = split($0, parts, "/");
                            print "lib/" parts[n];
                        } else {
                            print $0;
                        }
                    }' "${rsp_src}" > "_stage/pkg/${pkg_name}/link-cc.rsp"
                fi
            fi
        done
    fi
fi
%endif

%install
%if %{with from_source}
STAGE_DIR="_stage"
%else
STAGE_DIR="."
%endif

# Install compiler binary and sibling runtime directories under %{_libdir}/goose.
# Goose resolves /proc/self/exe on Linux and discovers stdlib/, tcclib/, and pkg/
# directly beside its real executable path without wrapper scripts.
install -d -m 0755 "%{buildroot}%{_libdir}/goose"
install -p -m 0755 "${STAGE_DIR}/goose" "%{buildroot}%{_libdir}/goose/goose"
cp -a "${STAGE_DIR}/stdlib" "%{buildroot}%{_libdir}/goose/stdlib"

if [ -d "${STAGE_DIR}/tcclib" ]; then
    cp -a "${STAGE_DIR}/tcclib" "%{buildroot}%{_libdir}/goose/tcclib"
fi
if [ -d "${STAGE_DIR}/pkg" ]; then
    cp -a "${STAGE_DIR}/pkg" "%{buildroot}%{_libdir}/goose/pkg"
fi

# Relative symlink in /usr/bin/goose -> ../lib64/goose/goose
install -d -m 0755 "%{buildroot}%{_bindir}"
ln -snf "../%{_lib}/goose/goose" "%{buildroot}%{_bindir}/goose"

# Man page (shipped in release tarball or generated directly by the compiler)
install -d -m 0755 "%{buildroot}%{_mandir}/man1"
if [ -f man/goose.1 ]; then
    install -p -m 0644 man/goose.1 "%{buildroot}%{_mandir}/man1/goose.1"
else
    "%{buildroot}%{_libdir}/goose/goose" help --man > "%{buildroot}%{_mandir}/man1/goose.1"
    chmod 0644 "%{buildroot}%{_mandir}/man1/goose.1"
fi

# Generate shell completions directly from the packaged compiler
install -d -m 0755 "%{buildroot}%{_datadir}/bash-completion/completions"
install -d -m 0755 "%{buildroot}%{_datadir}/zsh/site-functions"
install -d -m 0755 "%{buildroot}%{_datadir}/fish/vendor_completions.d"

"%{buildroot}%{_libdir}/goose/goose" completion bash > "%{buildroot}%{_datadir}/bash-completion/completions/goose"
"%{buildroot}%{_libdir}/goose/goose" completion zsh  > "%{buildroot}%{_datadir}/zsh/site-functions/_goose"
"%{buildroot}%{_libdir}/goose/goose" completion fish > "%{buildroot}%{_datadir}/fish/vendor_completions.d/goose.fish"

chmod 0644 \
    "%{buildroot}%{_datadir}/bash-completion/completions/goose" \
    "%{buildroot}%{_datadir}/zsh/site-functions/_goose" \
    "%{buildroot}%{_datadir}/fish/vendor_completions.d/goose.fish"

# Documentation, samples, and optional VS Code VSIX under /usr/share/goose
install -d -m 0755 "%{buildroot}%{_datadir}/goose"
if [ -d docs ]; then
    cp -a docs "%{buildroot}%{_datadir}/goose/docs"
fi
if [ -d samples ]; then
    cp -a samples "%{buildroot}%{_datadir}/goose/samples"
fi
if [ -d vscode ]; then
    cp -a vscode "%{buildroot}%{_datadir}/goose/vscode"
fi

# Collect third-party license notices if building from raw git tree without licenses/
if [ ! -d licenses ]; then
    mkdir -p licenses/tinycc
    if [ -f third_party/tinycc/COPYING ]; then
        cp -p third_party/tinycc/COPYING licenses/tinycc/
    fi
    if [ -f third_party/tinycc/RELICENSING ]; then
        cp -p third_party/tinycc/RELICENSING licenses/tinycc/
    fi
fi

%check
export GOOSE_HOME="$(mktemp -d)"
trap 'rm -rf "${GOOSE_HOME}"' EXIT

"%{buildroot}%{_libdir}/goose/goose" version
if [ -f samples/01_tour.goose ]; then
    "%{buildroot}%{_libdir}/goose/goose" check samples/01_tour.goose
    "%{buildroot}%{_libdir}/goose/goose" run samples/01_tour.goose >/dev/null
fi

%files
%license LICENSE licenses
%doc README.md
%{_bindir}/goose
%{_libdir}/goose/
%{_mandir}/man1/goose.1*
%{_datadir}/bash-completion/completions/goose
%{_datadir}/zsh/site-functions/_goose
%{_datadir}/fish/vendor_completions.d/goose.fish

%files doc
%license LICENSE
%{_datadir}/goose/

%changelog
* Thu Dec 10 2026 Safwan Ehfaz Saad (Knoah) <noreply@anrix.org> - 2026.6-1
- Package Goose programming language (v2026.6) for Fedora 45 (fc45)
- Bundle compiler, stdlib, TinyCC JIT runtime, builtin gfx/audio/ui/physics closures, man page, and shell completions
