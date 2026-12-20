#!/usr/bin/env bash
# Build the Swift tools in this repo and install their executables into a bin directory
# on your PATH (default: ~/.local/bin), by copying or symlinking.
#
# Usage: ./install.sh [options] [Package ...]     (see --help)
#
# With no package names, every folder containing a Package.swift is processed, so new
# tools are picked up automatically. Executable names are read from the
# `.executable(name: "...")` products declared in each Package.swift. Like scripts/ci.sh,
# the script keeps going after a failure and reports everything at the end.
#
# Output is coloured when it goes to a terminal. Set NO_COLOR=1 or pass --color never to
# turn that off, or --color always to keep colours when piping.
set -euo pipefail

orig_pwd="$PWD"
cd "$(dirname "$0")"

bin_dir="${INSTALL_BIN_DIR:-$HOME/.local/bin}"
link=0
build=1
uninstall=0
color_mode=auto
packages=()

# Colour codes start empty (plain output); setup_colors fills them in once the options are
# known. stdout and stderr are decided separately, so redirecting one of them never leaves
# escape codes in the other.
BOLD= DIM= RED= GRN= YLW= BLU= CYN= RST=
E_BOLD= E_RED= E_YLW= E_CYN= E_RST=

setup_colors() {
  local out=0 err=0
  case "$color_mode" in
    always) out=1; err=1 ;;
    never) ;;
    *)
      if [[ -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb ]]; then
        if [[ -t 1 ]]; then out=1; fi
        if [[ -t 2 ]]; then err=1; fi
      fi
      ;;
  esac
  if ((out)); then
    BOLD=$'\033[1m' DIM=$'\033[2m' RED=$'\033[31m' GRN=$'\033[32m'
    YLW=$'\033[33m' BLU=$'\033[34m' CYN=$'\033[36m' RST=$'\033[0m'
  fi
  if ((err)); then
    E_BOLD=$'\033[1m' E_RED=$'\033[31m' E_YLW=$'\033[33m' E_CYN=$'\033[36m' E_RST=$'\033[0m'
  fi
}

usage() {
  cat <<'EOF'
Usage: ./install.sh [options] [Package ...]

Builds each Swift package in release mode and installs its executables into a bin
directory (default: ~/.local/bin). With no package names, every folder containing a
Package.swift is processed.

Options:
  --bin-dir DIR   Install into DIR instead of ~/.local/bin (or set INSTALL_BIN_DIR).
  --copy          Copy the binaries (default). They keep working if .build is deleted.
  --link          Symlink to the binaries in each package's .build folder instead, so a
                  rebuild is picked up immediately.
  --no-build      Install what is already built; do not run swift build.
  --uninstall     Remove the executables from the bin directory.
  --color WHEN    Colour the output: auto (default, only on a terminal), always or never.
  --no-color      Same as --color never. The NO_COLOR environment variable also works.
  -h, --help      Show this help.

Examples:
  ./install.sh
  ./install.sh --link Mail VoiceMemos
  ./install.sh --bin-dir /usr/local/bin      # may need sudo
  ./install.sh --uninstall
EOF
}

die() {
  echo "error: $*" >&2
  exit 2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bin-dir)
      [[ $# -ge 2 ]] || die "--bin-dir needs a value"
      bin_dir="$2"
      shift 2
      ;;
    --bin-dir=*) bin_dir="${1#*=}"; shift ;;
    --copy) link=0; shift ;;
    --link) link=1; shift ;;
    --no-build) build=0; shift ;;
    --uninstall) uninstall=1; shift ;;
    --color)
      [[ $# -ge 2 ]] || die "--color needs a value (auto, always or never)"
      color_mode="$2"
      shift 2
      ;;
    --color=*) color_mode="${1#*=}"; shift ;;
    --no-color) color_mode=never; shift ;;
    -h | --help) usage; exit 0 ;;
    -*) die "unknown option: $1 (see --help)" ;;
    *) packages+=("$1"); shift ;;
  esac
done

case "$color_mode" in
  auto | always | never) ;;
  *) die "--color must be auto, always or never (got '$color_mode')" ;;
esac
setup_colors

# Message helpers. Progress goes to stdout, warnings and errors to stderr.
step() { printf '\n%s▸ %s%s%s\n' "$BOLD$BLU" "$1" "$RST" "${2:+ $DIM($2)$RST}"; }
ok() { printf '  %s✔%s %-8s %s\n' "$GRN" "$RST" "$1" "$2"; }
absent() { printf '  %s–%s %-8s %s\n' "$DIM" "$RST" "$1" "$2"; }
info() { printf '  %s%s%s\n' "$DIM" "$*" "$RST"; }
warn() { printf '%s⚠ %s%s\n' "$E_YLW" "$*" "$E_RST" >&2; }
fail() { printf '%s✘ %s%s\n' "$E_RED" "$*" "$E_RST" >&2; }

# /Users/me/.local/bin -> ~/.local/bin, for display only.
tilde() {
  if [[ "$1" == "$HOME"/* ]]; then printf '~/%s' "${1#"$HOME"/}"; else printf '%s' "$1"; fi
}

# Expand a leading ~ (the shell doesn't for --bin-dir=~/x) and make the path absolute
# relative to where the script was started, not the repo root we cd'd into.
bin_dir="${bin_dir/#\~/$HOME}"
bin_dir="${bin_dir%/}"
[[ "$bin_dir" == /* ]] || bin_dir="$orig_pwd/$bin_dir"

if [[ ${#packages[@]} -eq 0 ]]; then
  for manifest in */Package.swift; do
    [[ -f "$manifest" ]] && packages+=("$(dirname "$manifest")")
  done
fi

# Executable product names declared in a package's manifest.
products_of() {
  sed -n 's/.*\.executable(name: *"\([^"]*\)".*/\1/p' "$1/Package.swift"
}

install_one() { # $1 = built binary, $2 = executable name
  local src="$1" name="$2" dest="$bin_dir/$2" tmp
  mkdir -p "$bin_dir" || return 1
  if ((link)); then
    ln -sfn "$src" "$dest" || return 1
    ok linked "$(tilde "$dest") ${DIM}→${RST} $(tilde "$src")"
  else
    # Copy to a temp file, then rename into place. Overwriting a signed binary in place
    # can get the new copy killed on Apple silicon, and a rename also replaces a symlink
    # left by an earlier --link run instead of writing through it into .build.
    tmp="$(mktemp "$bin_dir/.$name.XXXXXX")" || return 1
    if ! { cp "$src" "$tmp" && chmod 755 "$tmp" && mv -f "$tmp" "$dest"; }; then
      rm -f "$tmp"
      return 1
    fi
    ok copied "$(tilde "$dest")"
  fi
}

# Header
if ((uninstall)); then
  printf '%sUninstalling%s from %s\n' "$BOLD" "$RST" "$(tilde "$bin_dir")"
else
  how=copies
  if ((link)); then how=symlinks; fi
  printf '%sInstalling%s into %s %s(%s)%s\n' "$BOLD" "$RST" "$(tilde "$bin_dir")" "$DIM" "$how" "$RST"
fi

installed_names=()
passed=()
failed=()
changed=0

for pkg in ${packages[@]+"${packages[@]}"}; do
  pkg="${pkg%/}"
  if [[ ! -f "$pkg/Package.swift" ]]; then
    fail "no Package.swift in '$pkg'"
    failed+=("$pkg: not a Swift package")
    continue
  fi

  names=()
  while IFS= read -r name; do
    if [[ -n "$name" ]]; then names+=("$name"); fi
  done < <(products_of "$pkg")
  if [[ ${#names[@]} -eq 0 ]]; then
    fail "$pkg: no executable products found in Package.swift"
    failed+=("$pkg: no executable products")
    continue
  fi

  step "$pkg" "${names[*]}"

  if ((uninstall)); then
    for name in "${names[@]}"; do
      dest="$bin_dir/$name"
      if [[ -e "$dest" || -L "$dest" ]]; then
        rm -f "$dest"
        ok removed "$(tilde "$dest")"
        changed=$((changed + 1))
      else
        absent "absent" "$(tilde "$dest")"
      fi
    done
    passed+=("$pkg")
    continue
  fi

  if ((build)); then
    info "swift build -c release"
    SECONDS=0
    if ! swift build -c release --package-path "$pkg"; then
      fail "$pkg: build failed"
      failed+=("$pkg: build failed")
      continue
    fi
    ok built "in ${SECONDS}s"
  fi

  if ! bin_path="$(swift build -c release --package-path "$pkg" --show-bin-path)"; then
    fail "$pkg: could not locate the build products"
    failed+=("$pkg: could not locate the build products")
    continue
  fi

  all_ok=1
  for name in "${names[@]}"; do
    src="$bin_path/$name"
    if [[ ! -x "$src" ]]; then
      fail "$src not found (build it first, or drop --no-build)"
      failed+=("$pkg: $name not built")
      all_ok=0
      continue
    fi
    if install_one "$src" "$name"; then
      installed_names+=("$name")
      changed=$((changed + 1))
    else
      fail "$pkg: could not install $name"
      failed+=("$pkg: $name install failed")
      all_ok=0
    fi
  done
  if ((all_ok)); then passed+=("$pkg"); fi
done

# Summary
printf '\n%sSummary%s\n' "$BOLD" "$RST"
for item in ${passed[@]+"${passed[@]}"}; do
  printf '  %s✔%s %s\n' "$GRN" "$RST" "$item"
done
for item in ${failed[@]+"${failed[@]}"}; do
  printf '  %s✘%s %s\n' "$RED" "$RST" "$item"
done

# Is the bin directory usable? Say so, and flag older copies that would shadow ours.
if ((!uninstall)) && ((${#installed_names[@]})); then
  case ":$PATH:" in
    *":$bin_dir:"*)
      for name in "${installed_names[@]}"; do
        resolved="$(command -v "$name" 2>/dev/null || true)"
        if [[ -n "$resolved" && "$resolved" != "$bin_dir/$name" ]]; then
          warn "'$name' currently resolves to $(tilde "$resolved") (another copy earlier on PATH, or cached by your shell: try 'hash -r')"
        fi
      done
      ;;
    *)
      path_hint="$bin_dir"
      if [[ "$bin_dir" == "$HOME"/* ]]; then path_hint="\$HOME/${bin_dir#"$HOME"/}"; fi
      warn "$(tilde "$bin_dir") is not on your PATH. Add this line to ~/.zshrc, then open a new terminal:"
      printf '    %sexport PATH="%s:$PATH"%s\n' "$E_CYN" "$path_hint" "$E_RST" >&2
      ;;
  esac
fi

if ((${#failed[@]})); then
  printf '\n%s✘ %d problem(s), see above.%s\n' "$RED" "${#failed[@]}" "$RST"
  exit 1
fi
if ((uninstall)); then
  printf '\n%s✔ Done%s: removed %d executable(s).\n' "$GRN" "$RST" "$changed"
else
  printf '\n%s✔ Done%s: installed %d executable(s) into %s.\n' "$GRN" "$RST" "$changed" "$(tilde "$bin_dir")"
fi