#!/usr/bin/env bash
#
# build_unix.sh -- Unix / macOS counterpart of build_windows.ps1
#
# Builds Tcl, Tk and the bundled extensions WITHOUT installing anything, stages
# a complete installation in a scratch directory that mirrors "/" (DESTDIR
# style), and only then merges the staged tree into the system -- using sudo
# for that one step if the destinations are not writable by the current user.
#
# Usage:
#   ./build_unix.sh [options] [phase ...]
#
# Phases (default: build stage install):
#   build     configure + make Tcl, Tk and the C extensions (no root needed)
#   stage     install everything into the stage directory: Tcl, Tk, the
#             extensions, critcl, tcllibc, tcllib and tklib (no root needed)
#   install   merge the stage into / (sudo if needed; lists anything it would
#             replace and asks first)
#   clean     remove the build and stage directories
#
# Layouts:
#   framework (macOS default) -- uses tcl/macosx and tk/macosx (GNUmakefile):
#       Tcl.framework, Tk.framework  in --framework-dir  (/Library/Frameworks)
#       tclsh9.x, wish9.x, tclsh, wish, critcl  in --prefix/bin  (/usr/local)
#       Wish.app link               in --app-dir         (/Applications/Utilities)
#       extensions, tcllib, tklib, critcl packages
#                                   in --pkg-dir         (/Library/Tcl)
#   unix (other systems; --no-framework on macOS) -- uses tcl/unix and tk/unix:
#       everything under --prefix   (/opt/tcl-tk), packages in --prefix/lib
#
# Options:
#   --framework       macOS framework layout (default on macOS)
#   --no-framework    plain Unix layout under one prefix (default elsewhere)
#   --prefix DIR      unix: install prefix; framework: bin/man/include prefix
#                     (env INSTALLDIR; default /opt/tcl-tk resp. /usr/local)
#   --framework-dir DIR   framework only (default /Library/Frameworks)
#   --app-dir DIR         framework only (default /Applications/Utilities)
#   --pkg-dir DIR     where extensions, tcllib, tklib and critcl go
#                     (default: framework /Library/Tcl, unix <prefix>/lib)
#   --build-dir DIR   out-of-tree build directory (env BUILD_ROOT,
#                     default ./build-macos or ./build-unix)
#   --stage-dir DIR   staging directory (env STAGE_ROOT,
#                     default ./stage-macos or ./stage-unix)
#   --ssl DIR         OpenSSL prefix (env SSL_INSTALL_FOLDER; macOS default:
#                     `brew --prefix openssl@3`; elsewhere found by pkg-config)
#   --jobs N          parallel make jobs (env JOBS, default: CPU count)
#   --vars FILE       build variables JSON (default ./build-vars.json)
#   --force           don't stop for an existing prefix, and install without
#                     asking even if existing files would be replaced
#   -h, --help
#
# Extra flags for every configure run can be passed in env CONFIGURE_FLAGS
# (the analogue of BUILD_CONFIG in build_windows.ps1).

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
cd "$SCRIPT_DIR"

die()  { echo "ERROR: $*" >&2; exit 1; }
log()  { echo; echo "==> $*"; }

OS=$(uname -s)

# ---------------------------------------------------------------- options ---

MODE=unix
[ "$OS" = Darwin ] && MODE=framework
PREFIX=${INSTALLDIR:-}
PREFIX_FROM_USER=0
[ -n "$PREFIX" ] && PREFIX_FROM_USER=1
FW_DIR=/Library/Frameworks
APP_DIR=/Applications/Utilities
PKG_DIR=
BUILD_ROOT=${BUILD_ROOT:-}
STAGE_ROOT=${STAGE_ROOT:-}
VARS_FILE=build-vars.json
FORCE=0
PHASES=()

if [ -z "${JOBS:-}" ]; then
    JOBS=$( (sysctl -n hw.ncpu || nproc || echo 4) 2>/dev/null | head -1)
fi

while [ $# -gt 0 ]; do
    case $1 in
        --framework)     MODE=framework; shift ;;
        --no-framework)  MODE=unix; shift ;;
        --prefix)        PREFIX=$2; PREFIX_FROM_USER=1; shift 2 ;;
        --framework-dir) FW_DIR=$2; shift 2 ;;
        --app-dir)       APP_DIR=$2; shift 2 ;;
        --pkg-dir)       PKG_DIR=$2; shift 2 ;;
        --build-dir)     BUILD_ROOT=$2; shift 2 ;;
        --stage-dir)     STAGE_ROOT=$2; shift 2 ;;
        --ssl)           SSL_INSTALL_FOLDER=$2; shift 2 ;;
        --jobs)          JOBS=$2; shift 2 ;;
        --vars)          VARS_FILE=$2; shift 2 ;;
        --force)         FORCE=1; shift ;;
        -h|--help)       sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
        build|stage|install|clean) PHASES+=("$1"); shift ;;
        *) die "unknown argument: $1 (try --help)" ;;
    esac
done
[ ${#PHASES[@]} -eq 0 ] && PHASES=(build stage install)

if [ $MODE = framework ]; then
    [ "$OS" = Darwin ] || die "--framework is only available on macOS"
    PREFIX=${PREFIX:-/usr/local}
    PKG_DIR=${PKG_DIR:-/Library/Tcl}
    BUILD_ROOT=${BUILD_ROOT:-$SCRIPT_DIR/build-macos}
    STAGE_ROOT=${STAGE_ROOT:-$SCRIPT_DIR/stage-macos}
else
    PREFIX=${PREFIX:-/opt/tcl-tk}
    PKG_DIR=${PKG_DIR:-${PREFIX%/}/lib}
    BUILD_ROOT=${BUILD_ROOT:-$SCRIPT_DIR/build-unix}
    STAGE_ROOT=${STAGE_ROOT:-$SCRIPT_DIR/stage-unix}
fi

for v in PREFIX FW_DIR APP_DIR PKG_DIR; do
    case ${!v} in /*) ;; *) die "$v (${!v}) must be an absolute path" ;; esac
    printf -v "$v" '%s' "${!v%/}"
done
BIN_DIR=$PREFIX/bin

mkdir -p "$BUILD_ROOT" "$STAGE_ROOT"
BUILD_ROOT=$(cd "$BUILD_ROOT" && pwd)
STAGE_ROOT=$(cd "$STAGE_ROOT" && pwd)
case $STAGE_ROOT in
    /|"$HOME"|"$SCRIPT_DIR") die "refusing to use $STAGE_ROOT as the stage directory (it is wiped)" ;;
esac

# The install locations are compiled into the binaries (install names,
# tclConfig.sh, library search paths), so a build tree is only good for one
# configuration.
CONFIG_SIG="mode=$MODE prefix=$PREFIX pkgdir=$PKG_DIR"
[ $MODE = framework ] && CONFIG_SIG="$CONFIG_SIG fwdir=$FW_DIR appdir=$APP_DIR"
if [ -f "$BUILD_ROOT/.config" ] && [ "$(cat "$BUILD_ROOT/.config")" != "$CONFIG_SIG" ]; then
    die "$BUILD_ROOT was configured as: $(cat "$BUILD_ROOT/.config")
       now requested:           $CONFIG_SIG
       Run '$0 clean' (with the same options) or use --build-dir."
fi
echo "$CONFIG_SIG" >"$BUILD_ROOT/.config"

# ---------------------------------------------------- build-vars.json load ---
# The file is a flat object of "KEY": "value" strings, so a small sed parser is
# enough (no jq/python dependency).  Variables already set in the environment
# win.  TCLSH is ignored: on Unix we use the tclsh we build.

if [ -f "$VARS_FILE" ]; then
    echo "Loading build variables from $VARS_FILE"
    while IFS='=' read -r key val; do
        [ "$key" = TCLSH ] && continue
        # Shell variables only, deliberately NOT exported: names such as
        # TCL_BUILD_DIR mean something else to the macosx GNUmakefiles.
        [ -z "${!key:-}" ] && printf -v "$key" '%s' "$val"
    done < <(sed -n 's/^[[:space:]]*"\([A-Za-z0-9_]*\)"[[:space:]]*:[[:space:]]*"\(.*\)"[[:space:]]*,\{0,1\}[[:space:]]*$/\1=\2/p' "$VARS_FILE")
fi

for v in TCL_BUILD_DIR TK_BUILD_DIR TCL_MAJOR_MINOR TDOM_BUILD_DIR TCLTLS_BUILD_DIR \
         IMG_BUILD_DIR TKTABLE_BUILD_DIR TCLUDP_BUILD_DIR TKTREECTRL_BUILD_DIR \
         CRITCL_BUILD_DIR TCLLIB_BUILD_DIR TKLIB_BUILD_DIR; do
    [ -n "${!v:-}" ] || die "$v is not set (check $VARS_FILE)"
done

# OpenSSL: explicit > Homebrew (macOS) > let tcltls find it via pkg-config.
if [ -z "${SSL_INSTALL_FOLDER:-}" ] && [ "$OS" = Darwin ] && command -v brew >/dev/null; then
    SSL_INSTALL_FOLDER=$(brew --prefix openssl@3 2>/dev/null || true)
fi
if [ -n "${SSL_INSTALL_FOLDER:-}" ] && [ ! -d "$SSL_INSTALL_FOLDER" ]; then
    die "SSL_INSTALL_FOLDER $SSL_INSTALL_FOLDER does not exist.  An OpenSSL installation is necessary for this build."
fi

echo "LAYOUT=$MODE"
echo "PREFIX=$PREFIX"
[ $MODE = framework ] && { echo "FRAMEWORK_DIR=$FW_DIR"; echo "APP_DIR=$APP_DIR"; }
echo "PKG_DIR=$PKG_DIR"
echo "BUILD_ROOT=$BUILD_ROOT"
echo "STAGE_ROOT=$STAGE_ROOT"
echo "SSL_INSTALL_FOLDER=${SSL_INSTALL_FOLDER:-<pkg-config>}"
echo "JOBS=$JOBS"
echo "PHASES=${PHASES[*]}"

# ---------------------------------------------------------------- helpers ---

src_dir() { (cd "$SCRIPT_DIR/$1" && pwd); }

TCL_SRC=$(src_dir "$TCL_BUILD_DIR")
TK_SRC=$(src_dir "$TK_BUILD_DIR")

# Tcl/Tk build trees (where tclConfig.sh / tkConfig.sh live) that the
# extensions are configured against.
if [ $MODE = framework ]; then
    TCL_B=$BUILD_ROOT/tcl/Deployment
    TK_B=$BUILD_ROOT/tk/Deployment
else
    TCL_B=$BUILD_ROOT/tcl
    TK_B=$BUILD_ROOT/tk
fi

# configure_pkg NAME SRCDIR [configure args...]
#   Out-of-tree configure into $BUILD_ROOT/NAME.  Re-runs only if no Makefile.
#   "sh configure" is used because source trees unpacked on some file systems
#   (or from Windows) lose their execute bits.
configure_pkg() {
    local name=$1 src=$2; shift 2
    local bdir=$BUILD_ROOT/$name
    mkdir -p "$bdir"
    if [ ! -f "$bdir/Makefile" ]; then
        log "Configuring $name"
        # shellcheck disable=SC2086
        (cd "$bdir" && CONFIG_SHELL=/bin/sh /bin/sh "$src/configure" \
            --prefix="$PREFIX" --exec-prefix="$PREFIX" --libdir="$PKG_DIR" \
            "$@" ${CONFIGURE_FLAGS:-}) \
            || die "configure failed for $name"
    fi
}

make_pkg() {
    local name=$1; shift
    log "Building $name"
    make -C "$BUILD_ROOT/$name" -j"$JOBS" "$@" || die "make failed for $name"
}

stage_pkg() {
    local name=$1 target=${2:-install}; shift; [ $# -gt 0 ] && shift
    log "Staging $name ($target)"
    # Most packages honour DESTDIR; Img's top-level Makefile only honours the
    # older INSTALL_ROOT.  No Makefile here uses both, so pass both.
    make -C "$BUILD_ROOT/$name" $target DESTDIR="$STAGE_ROOT" INSTALL_ROOT="$STAGE_ROOT" "$@" \
        || die "make install (staged) failed for $name"
}

# mac_make SRCDIR TARGET [make args...]
#   Drive tcl/macosx or tk/macosx/GNUmakefile.  "deploy" builds an optimized,
#   stripped Tcl.framework / Tk.framework under $BUILD_ROOT/{tcl,tk};
#   "install-deploy" installs it (into DESTDIR).
#   The settings are passed in the ENVIRONMENT, not as make arguments: the
#   GNUmakefile reads them with "?=", but command-line variables would also be
#   inherited by the inner unix Makefile and override its own variables of the
#   same name (BUILD_DIR there is ".", used for -I; overriding it breaks the
#   build with "tclDTrace.h file not found").
#   TCL_BUILD_DIR is always set: tk/macosx/GNUmakefile looks there for the Tcl
#   build and, if it finds no tclConfig.sh, silently falls back to an INSTALLED
#   Tcl.framework (possibly a different version).
mac_make() {
    local src=$1 target=$2; shift 2
    env BUILD_DIR="$BUILD_ROOT" TCL_BUILD_DIR="$TCL_B" \
        INSTALL_PATH="$FW_DIR" PREFIX="$PREFIX" \
        APPLICATION_INSTALL_PATH="$APP_DIR" \
        EXTRA_CONFIGURE_ARGS="${CONFIGURE_FLAGS:-}" "$@" \
        make -C "$src/macosx" -j"$JOBS" "$target"
}

# Run the *staged* tclsh: point the dynamic loader (and, for a framework, the
# script library) at the stage instead of the final location.
#  - unix: Tcl 9 carries its script library inside libtcl as a zipfs archive,
#    so TCL_LIBRARY must NOT be set (there is no lib/tcl9.x on disk).
#  - framework: built with --disable-zipfs; the library is in the framework's
#    Resources/Scripts.  Set it explicitly so an already-installed
#    /Library/Frameworks/Tcl.framework can never be picked up instead.
staged_tclsh() {
    if [ $MODE = framework ]; then
        env -u TK_LIBRARY \
            DYLD_FRAMEWORK_PATH="$STAGE_ROOT$FW_DIR" \
            TCL_LIBRARY="$STAGE_ROOT$FW_DIR/Tcl.framework/Versions/$TCL_MAJOR_MINOR/Resources/Scripts" \
            TCLLIBPATH="$STAGE_ROOT$PKG_DIR" \
            "$STAGE_ROOT$BIN_DIR/tclsh$TCL_MAJOR_MINOR" "$@"
    else
        local var=LD_LIBRARY_PATH
        [ "$OS" = Darwin ] && var=DYLD_LIBRARY_PATH
        env -u TCL_LIBRARY -u TK_LIBRARY \
            "$var=$STAGE_ROOT$PREFIX/lib${!var:+:${!var}}" \
            TCLLIBPATH="$STAGE_ROOT$PKG_DIR" \
            "$STAGE_ROOT$BIN_DIR/tclsh$TCL_MAJOR_MINOR" "$@"
    fi
}

# Fix execute bits that make(1) or the installers need to run directly.
fix_exec_bits() {
    local d
    for d in "$@"; do
        find "$d" -type f \( -name configure -o -name install-sh -o -name '*.sh' \
             -o -name config.guess -o -name config.sub -o -name mkinstalldirs \
             -o -name installManPage -o -name ldAix \) -exec chmod +x {} + 2>/dev/null || true
    done
}

# The C extensions (twapi is Windows-only and is skipped).
# Format: name|source dir var|needs tk (0/1)|extra configure args|install targets
#   Img: "install" also renders man pages with tcllib's dtplite, which does not
#   exist until tcllib is staged, so only its libraries are installed (the
#   Windows build does not install Img docs either).
EXTENSIONS=(
    "tdom|TDOM_BUILD_DIR|0||install"
    "tcltls|TCLTLS_BUILD_DIR|0|SSL|install"
    "img|IMG_BUILD_DIR|1||install-libraries"
    "tktable|TKTABLE_BUILD_DIR|1||install"
    "tcludp|TCLUDP_BUILD_DIR|0||install"
    "tktreectrl|TKTREECTRL_BUILD_DIR|1||install"
)

# ------------------------------------------------------------------ build ---

phase_build() {
    if [ $MODE = unix ] && [ -d "$PREFIX" ] && [ $PREFIX_FROM_USER -eq 0 ] && [ $FORCE -eq 0 ]; then
        die "INSTALLDIR $PREFIX already exists.  Use --prefix to name a directory that does not exist, or --force."
    fi

    fix_exec_bits "$TCL_SRC" "$TK_SRC"

    if [ $MODE = framework ]; then
        log "Building Tcl.framework"
        mac_make "$TCL_SRC" deploy || die "Tcl framework build failed"
        log "Building Tk.framework"
        mac_make "$TK_SRC" deploy || die "Tk framework build failed"
        grep -q -- "--with-tcl=$TCL_B" "$TK_B/config.log" \
            || die "Tk was not configured against $TCL_B (see $TK_B/config.log)"
    else
        configure_pkg tcl "$TCL_SRC/unix"
        make_pkg tcl
        # Aqua on macOS (Tk's unix configure defaults to X11 everywhere).
        local tkflags=()
        [ "$OS" = Darwin ] && tkflags+=(--enable-aqua)
        configure_pkg tk "$TK_SRC/unix" --with-tcl="$TCL_B" "${tkflags[@]}"
        make_pkg tk
    fi
    [ -f "$TCL_B/tclConfig.sh" ] || die "no tclConfig.sh in $TCL_B"
    [ -f "$TK_B/tkConfig.sh" ]   || die "no tkConfig.sh in $TK_B"

    # Extensions, built against the *uninstalled* Tcl/Tk build trees.
    local entry name var needtk extra src args
    for entry in "${EXTENSIONS[@]}"; do
        IFS='|' read -r name var needtk extra _ <<<"$entry"
        src=$(src_dir "${!var}")
        fix_exec_bits "$src"
        args=(--with-tcl="$TCL_B")
        [ "$needtk" = 1 ] && args+=(--with-tk="$TK_B")
        if [ "$extra" = SSL ] && [ -n "${SSL_INSTALL_FOLDER:-}" ]; then
            args+=(--with-openssl-dir="$SSL_INSTALL_FOLDER")
        fi
        configure_pkg "$name" "$src" "${args[@]}"
        make_pkg "$name"
    done
}

# ------------------------------------------------------------------ stage ---

phase_stage() {
    [ -f "$TCL_B/Makefile" ] || die "nothing built yet -- run the build phase first"

    # The stage mirrors "/" and is rebuilt from scratch every time.
    rm -rf "$STAGE_ROOT"
    mkdir -p "$STAGE_ROOT"

    if [ $MODE = framework ]; then
        log "Staging Tcl.framework"
        mac_make "$TCL_SRC" install-deploy DESTDIR="$STAGE_ROOT" || die "Tcl framework install (staged) failed"
        log "Staging Tk.framework"
        mac_make "$TK_SRC" install-deploy DESTDIR="$STAGE_ROOT" || die "Tk framework install (staged) failed"
    else
        stage_pkg tcl
        stage_pkg tk
        # Convenience symlinks, as most Unix users expect "tclsh"/"wish".
        # (The macosx GNUmakefiles create these themselves.)
        ln -sf "tclsh$TCL_MAJOR_MINOR" "$STAGE_ROOT$BIN_DIR/tclsh"
        ln -sf "wish$TCL_MAJOR_MINOR"  "$STAGE_ROOT$BIN_DIR/wish"
    fi
    [ -x "$STAGE_ROOT$BIN_DIR/tclsh$TCL_MAJOR_MINOR" ] \
        || die "staged tclsh not found at $STAGE_ROOT$BIN_DIR/tclsh$TCL_MAJOR_MINOR"

    local entry name var needtk extra targets
    for entry in "${EXTENSIONS[@]}"; do
        IFS='|' read -r name var needtk extra targets <<<"$entry"
        stage_pkg "$name" "$targets"
    done

    # Critcl: staged with DESTDIR; it compiles critcl::md5c and
    # critcl::callback with the staged tclsh during "install".
    log "Staging critcl"
    # critcl compiles into a cache at $HOME/.critcl.  Give it a private HOME so
    # it never touches (or trips over a root-owned, left over from an earlier
    # "sudo" install) ~/.critcl.  Its installer also turns "permission denied"
    # into a hint and exit status 0, so check the result explicitly.
    mkdir -p "$BUILD_ROOT/critcl-home"
    (cd "$(src_dir "$CRITCL_BUILD_DIR")" &&
        HOME="$BUILD_ROOT/critcl-home" DESTDIR="$STAGE_ROOT" \
        staged_tclsh build.tcl install --prefix "$PREFIX" --lib-dir "$PKG_DIR") \
        || die "critcl install (staged) failed"
    local p
    for p in critcl_md5c_tcl critcl_callback_tcl; do
        ls -d "$STAGE_ROOT$PKG_DIR/$p"* >/dev/null 2>&1 \
            || die "critcl did not produce its $p* package (see output above)"
    done
    # The critcl launcher hard-codes the absolute path of the tclsh that ran
    # the installer, i.e. the staged one.  Point it at the final location.
    local app=$STAGE_ROOT$BIN_DIR/critcl
    if [ -f "$app" ]; then
        sed -e "s|$STAGE_ROOT/|/|g" "$app" >"$app.tmp" && mv "$app.tmp" "$app"
        chmod 755 "$app"
    fi

    # tcllibc (critcl-compiled accelerators) -- builds into the source tree,
    # using critcl::app from the stage (found through TCLLIBPATH).
    local tcllib_src tklib_src ver
    tcllib_src=$(src_dir "$TCLLIB_BUILD_DIR")
    tklib_src=$(src_dir "$TKLIB_BUILD_DIR")
    log "Building tcllibc"
    (cd "$tcllib_src" && HOME="$BUILD_ROOT/critcl-home" staged_tclsh ./sak.tcl critcl) \
        || die "tcllibc build failed"
    [ -f "$tcllib_src/modules/tcllibc/pkgIndex.tcl" ] || die "tcllibc was not built"

    # tcllib / tklib each go in their own <pkg-dir>/<name><version> directory.
    ver=$(sed -n 's/^package_version[[:space:]]*//p' "$tcllib_src/support/installation/version.tcl")
    log "Staging tcllib $ver"
    (cd "$tcllib_src" && staged_tclsh installer.tcl -no-gui -no-html -no-examples \
        -pkgs -pkg-path "$STAGE_ROOT$PKG_DIR/tcllib$ver" -no-apps -no-nroff -no-wait) \
        || die "tcllib install (staged) failed"

    ver=$(sed -n 's/^package_version[[:space:]]*//p' "$tklib_src/support/installation/version.tcl")
    log "Staging tklib $ver"
    (cd "$tklib_src" && staged_tclsh installer.tcl -no-gui -no-html -no-examples \
        -pkgs -pkg-path "$STAGE_ROOT$PKG_DIR/tklib$ver" -no-apps -no-nroff -no-wait) \
        || die "tklib install (staged) failed"

    # Nothing in the stage should refer to the stage itself.
    log "Checking staged tree for leaked stage paths"
    if grep -rIl -- "$STAGE_ROOT" "$STAGE_ROOT" 2>/dev/null; then
        echo "WARNING: the files above mention $STAGE_ROOT" >&2
    else
        echo "OK"
    fi

    log "Staged.  Top-level destinations:"
    (cd "$STAGE_ROOT" && find . -mindepth 1 -maxdepth 3 -type d | sed 's|^\.||' | sort |
        awk -v fw="$FW_DIR" -v pk="$PKG_DIR" -v pr="$PREFIX" -v ap="$APP_DIR" \
            '$0==fw||$0==pk||$0==pr"/bin"||$0==ap||$0==pr {print "  " $0}')
}

# ---------------------------------------------------------------- install ---

phase_install() {
    [ -x "$STAGE_ROOT$BIN_DIR/tclsh$TCL_MAJOR_MINOR" ] || die "nothing staged -- run the stage phase first"

    # 1. Anything already present that would be replaced?
    local conflicts=$BUILD_ROOT/install-conflicts.txt n
    (cd "$STAGE_ROOT" && find . ! -type d | sed 's|^\.||' | while IFS= read -r f; do
        if [ -e "$f" ] || [ -L "$f" ]; then echo "$f"; fi
    done) >"$conflicts"
    n=$(wc -l <"$conflicts" | tr -d ' ')
    if [ "$n" -gt 0 ]; then
        echo
        echo "The install would REPLACE $n existing file(s)/link(s)."
        # The ones that change which Tcl/Tk is the default, i.e. affect other
        # installed versions, not just an older copy of this one:
        local defaults
        defaults=$(grep -E '/Versions/Current$|\.framework/[^/]+$|/bin/(tclsh|wish)$|/Wish( Shell)?\.app$' \
                   "$conflicts" | while IFS= read -r f; do
                       if [ -L "$f" ] && [ -L "$STAGE_ROOT$f" ]; then
                           old=$(readlink "$f") new=$(readlink "$STAGE_ROOT$f")
                           [ "$old" != "$new" ] && echo "  $f: $old -> $new"
                       else echo "  $f"; fi
                   done || true)
        if [ -n "$defaults" ]; then
            echo
            echo "These change the DEFAULT Tcl/Tk on this system:"
            echo "$defaults"
        fi
        echo
        echo "Replaced files per location:"
        awk -v fw="$FW_DIR" -v pk="$PKG_DIR" -v pr="$PREFIX" -v ap="$APP_DIR" '
            { k = "other" }
            index($0, fw "/") == 1 { split(substr($0, length(fw) + 2), a, "/"); k = fw "/" a[1] }
            index($0, pk "/") == 1 { split(substr($0, length(pk) + 2), a, "/"); k = pk "/" a[1] }
            index($0, ap "/") == 1 { k = ap }
            index($0, pr "/") == 1 && k == "other" { split(substr($0, length(pr) + 2), a, "/"); k = pr "/" a[1] }
            { c[k]++ }
            END { for (k in c) printf "  %6d  %s\n", c[k], k }' "$conflicts" | sort -k2
        echo "  (full list: $conflicts)"
        if [ $FORCE -eq 0 ]; then
            if [ -t 0 ]; then
                local answer
                read -r -p "Replace them? [y/N] " answer
                case $answer in [yY]*) ;; *) die "install cancelled" ;; esac
            else
                die "existing files would be replaced; re-run with --force to allow it"
            fi
        fi
    fi

    # 2. Root needed?  Yes if any destination directory that already exists
    #    is not writable by us (new directories are created inside those).
    local SUDO= d
    if [ "$(id -u)" -ne 0 ]; then
        while IFS= read -r d; do
            if [ -d "$d" ] && [ ! -w "$d" ]; then SUDO=sudo; break; fi
        done < <(cd "$STAGE_ROOT" && find . -type d | sed 's|^\.||; s|^$|/|')
    fi
    if [ -n "$SUDO" ]; then
        echo "Some destinations are not writable by $(id -un); using sudo for the copy."
        sudo -v || die "sudo authentication failed"
    fi

    # 3. Merge the stage into /.
    #    Only files, links and directories that do NOT exist yet go into the
    #    archive.  Existing directories (/Applications is root:admin 775,
    #    /usr/local, /Library/Frameworks, ...) are never in it, so their
    #    owner, mode and times cannot change.  (bsdtar, the macOS tar, has no
    #    --no-overwrite-dir.)  --no-same-owner makes new files belong to
    #    whoever extracts (root under sudo), not to the user who built them.
    local list=$BUILD_ROOT/install-list.txt
    (cd "$STAGE_ROOT" && find . -mindepth 1 | while IFS= read -r f; do
        if [ -d "$f" ] && [ ! -L "$f" ] && [ -d "${f#.}" ]; then continue; fi
        printf '%s\n' "$f"
    done) >"$list"
    log "Installing $(wc -l <"$list" | tr -d ' ') entries from $STAGE_ROOT -> /"
    # Check the list can be archived before anything is extracted.
    tar -C "$STAGE_ROOT" -cf /dev/null --no-recursion -T "$list" \
        || die "cannot archive the staged files; nothing was installed"
    tar -C "$STAGE_ROOT" -cf - --no-recursion -T "$list" |
        $SUDO tar -C / -xf - --no-same-owner \
        || die "install copy failed (it may be partial; re-running install is safe)"

    log "Done.  Try: $BIN_DIR/tclsh$TCL_MAJOR_MINOR"
}

phase_clean() {
    log "Removing $BUILD_ROOT and $STAGE_ROOT"
    rm -rf "$BUILD_ROOT" "$STAGE_ROOT"
}

# Only the copy in "install" ever needs root, and the script calls sudo for
# it.  Building or staging as root leaves root-owned files behind (and a
# root-owned ~/.critcl, which breaks later critcl runs).
if [ "$(id -u)" -eq 0 ]; then
    for p in "${PHASES[@]}"; do
        case $p in build|stage)
            die "do not run the $p phase as root; run the script as yourself (it uses sudo for the install copy only)" ;;
        esac
    done
fi

for p in "${PHASES[@]}"; do
    "phase_$p"
done
