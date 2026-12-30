#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Installs Rattle MPE (a research preview) for the user who runs it, without root:
#
#     curl -fsSL https://punnerud.github.io/rattle-mpe/install.sh | sh
#
# Read it first if you like: all it does is below, and nothing runs before the last line, so a download that was cut
# short does nothing. It fetches two archives from the project's GitHub release over https (one with --without-proofs),
# checks each sha256 against the one written here, and unpacks them into PREFIX (default ~/.local). It uses no sudo
# and edits no shell file.

set -eu

# Where the releases are. Only https, from our repository.
RELEASES=https://github.com/punnerud/rattle-mpe/releases/download

# BEGIN releases (tools/linux/stamp-install.sh writes this block)
LATEST=2026.12.30
release_of() {
  case $1 in
    2026.12.30) tag=linux-2026-12-30 sha256=56e9707b3c9362254e207e16f07416f72ea30cd24a030f3bd719f44fb314254e proofs_sha256=2ed6c1c797e034b3f90400bb8f684bbe119576b46f5127fe4e248a950d77a6ac ;;
    *) return 1 ;;
  esac
}
# END releases

usage() {
  cat << 'END'
usage: install.sh [--version V] [--prefix DIR] [--without-proofs] [--force]
       install.sh --uninstall [--version V] [--prefix DIR]
       install.sh --help

Installs Rattle MPE into DIR/share/rattle-mpe/V, with the commands rattle, rattle-linux and rattle-prove in DIR/bin.
DIR is ~/.local, or $RATTLE_MPE_PREFIX. Piped: curl -fsSL URL | sh -s -- --prefix DIR

  --version V   install (or remove) version V, not the latest
  --without-proofs
                leave out the proof results of the standard library (rattle-mpe-proofs, about 3 GB unpacked).
                The first --prove then proves the library itself: about 45 minutes on 4 processors
  --force       replace a program of one of these names that this script didn't install
  --uninstall   remove it. Your proof cache (~/.cache/rattle-prove) stays
END
}

say() { printf 'install.sh: %s\n' "$*"; }
die() { printf 'install.sh: error: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" > /dev/null 2>&1; }

# The system: x86-64 Linux with AVX2, or a word on what to do instead.
check_system() {
  system=$(uname -s) machine=$(uname -m)
  case $system-$machine in
    Linux-x86_64 | Linux-amd64) ;;
    Darwin-arm64)
      printf '%s\n' "install.sh: on a Mac with Apple silicon, install with Homebrew:" "" \
        "    brew install punnerud/rattle/rattle-macos" "" "Nothing was installed." >&2
      exit 1 ;;
    *) die "there is no build for $system on $machine. Rattle MPE runs on x86-64 Linux with AVX2 and on Apple silicon Macs" ;;
  esac
  cpuinfo=${RATTLE_CPUINFO:-/proc/cpuinfo}
  if [ -r "$cpuinfo" ]; then
    for feature in avx2 bmi2 fma; do
      grep -qw "$feature" "$cpuinfo" || die "this processor lacks $feature. Rattle needs an x86-64 processor with AVX2"
    done
  fi
}

sha256_of() {
  if have sha256sum; then sha256sum "$1" | cut -d ' ' -f 1
  elif have shasum; then shasum -a 256 "$1" | cut -d ' ' -f 1
  else die "no sha256sum, so the download can't be checked"
  fi
}

# fetch URL FILE: https only. A path, or a server on this machine, is for the tests, which change RELEASES above.
fetch() {
  case $1 in
    https://*)
      if have curl; then curl --fail --location --silent --show-error --proto '=https' --output "$2" "$1"
      elif have wget; then wget --quiet --https-only --output-document="$2" "$1"
      else die "neither curl nor wget is here"
      fi ;;
    http://127.0.0.1:*)
      if have curl; then curl --fail --silent --show-error --output "$2" "$1"
      elif have wget; then wget --quiet --output-document="$2" "$1"
      else die "neither curl nor wget is here"
      fi ;;
    /*) cp "$1" "$2" ;;
    *) die "not an https address: $1" ;;
  esac
}

# get ARCHIVE SHA256: fetches it from the release into $work, and checks it.
get() {
  say "fetching $1"
  fetch "$RELEASES/$tag/$1" "$work/$1" || die "the download failed. Nothing was changed"
  found=$(sha256_of "$work/$1")
  [ "$found" = "$2" ] || die "the sha256 of $1 is $found, and it has to be $2. Nothing was changed"
}

# Whether DIR/bin/NAME is a link that this script made.
is_ours() { [ -L "$1" ] && case $(readlink "$1") in ../share/rattle-mpe/*) true ;; *) false ;; esac; }

uninstall() {
  removed=
  for name in rattle rattle-linux rattle-prove; do
    link=$prefix/bin/$name
    if is_ours "$link"; then
      case $(readlink "$link") in
        ../share/rattle-mpe/"${version:-*}"/*) rm -f "$link"; removed=yes ;;
        ../share/rattle-mpe/*) [ -n "$version" ] || { rm -f "$link"; removed=yes; } ;;
      esac
    fi
  done
  if [ -n "$version" ]; then
    [ -d "$prefix/share/rattle-mpe/$version" ] || die "version $version isn't in $prefix"
    rm -rf "${prefix:?}/share/rattle-mpe/${version:?}"
    rmdir "$prefix/share/rattle-mpe" 2> /dev/null || true
  else
    [ -d "$prefix/share/rattle-mpe" ] || [ -n "$removed" ] || die "nothing of Rattle MPE is in $prefix"
    rm -rf "${prefix:?}/share/rattle-mpe"
  fi
  say "removed from $prefix. Your proof cache, if any, is still in ~/.cache/rattle-prove"
}

install_version() {
  [ -n "$version" ] || version=$LATEST
  [ -n "$version" ] || die "no release for Linux is written into this script yet"
  case $version in *[!0-9.]*) die "not a version: $version" ;; esac
  tag= sha256= proofs_sha256=
  release_of "$version" || die "this script doesn't know version $version, so it can't check it"
  for tool in tar gzip mktemp readlink; do have "$tool" || die "$tool is needed"; done

  for name in rattle rattle-linux rattle-prove; do
    link=$prefix/bin/$name
    if { [ -e "$link" ] || [ -L "$link" ]; } && ! is_ours "$link"; then
      [ -n "$force" ] || die "$link is there already, and this script didn't make it. --force replaces it"
      [ ! -d "$link" ] || die "$link is a folder"
    fi
  done

  home=$prefix/share/rattle-mpe
  mkdir -p "$home" "$prefix/bin"
  work=$(mktemp -d "$home/.new.XXXXXX")
  # Whatever goes wrong before the last move leaves what was installed as it was.
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT TERM

  archive=rattle-mpe-$version-x86_64-linux.tar.gz
  proofs_archive=rattle-mpe-proofs-$version-x86_64-linux.tar.gz
  get "$archive" "$sha256"
  [ -z "$proofs" ] || get "$proofs_archive" "$proofs_sha256"
  say "sha256 as expected; unpacking"
  mkdir "$work/in"
  tar -xzf "$work/$archive" -C "$work/in" || die "unpacking failed. Nothing was changed"
  [ -z "$proofs" ] || tar -xzf "$work/$proofs_archive" -C "$work/in" || die "unpacking failed. Nothing was changed"
  new=$work/in/rattle-mpe-$version
  [ -x "$new/compiler/rattle" ] && [ -x "$new/bin/rattle" ] || die "the archive isn't laid out as expected"
  [ -z "$proofs" ] || [ -f "$new/store/key-source" ] || die "the archive of the proof results isn't laid out as expected"

  [ ! -e "$home/$version" ] || mv "$home/$version" "$work/old"
  if ! mv "$new" "$home/$version"; then
    [ ! -e "$work/old" ] || mv "$work/old" "$home/$version"
    die "couldn't move the new version into place"
  fi
  for name in rattle rattle-linux rattle-prove; do
    rm -f "$prefix/bin/$name"
    ln -s "../share/rattle-mpe/$version/bin/$name" "$prefix/bin/$name"
  done
  rm -rf "$work"
  trap - EXIT HUP INT TERM

  say "Rattle MPE $version is installed in $home/$version"
  [ -n "$proofs" ] || say "without the proof results: the first --prove proves the standard library itself (about 45 minutes)"
  # What `--prove` uses besides the package.
  missing=
  for tool in bash awk find xargs sha256sum; do have "$tool" || missing="$missing $tool"; done
  { have perl && perl -e 'use strict; use warnings; use Fcntl; use POSIX' 2> /dev/null; } || missing="$missing perl"
  [ -z "$missing" ] || say "to prove programs (--prove), and to build with rattle-linux, install:$missing"
  case :$PATH: in
    *:"$prefix/bin":*) say "try: rattle-linux --help" ;;
    *) say "add it to your PATH, for this shell and in your shell's start file:"
       printf '\n    export PATH="%s/bin:$PATH"\n\n' "$prefix" ;;
  esac
}

main() {
  version= force= removing= proofs=yes
  prefix=${RATTLE_MPE_PREFIX:-}
  while [ $# -gt 0 ]; do
    case $1 in
      --help | -h) usage; return 0 ;;
      --version) [ $# -ge 2 ] || die "--version needs a value"; version=$2; shift ;;
      --prefix) [ $# -ge 2 ] || die "--prefix needs a folder"; prefix=$2; shift ;;
      --force) force=yes ;;
      --without-proofs) proofs= ;;
      --uninstall) removing=yes ;;
      *) die "unknown option $1 (see --help)" ;;
    esac
    shift
  done
  if [ -z "$prefix" ]; then
    [ -n "${HOME:-}" ] || die "HOME isn't set; give --prefix"
    prefix=$HOME/.local
  fi
  case $prefix in /*) ;; *) prefix=$(pwd)/$prefix ;; esac
  case $version in *[!0-9.]*) die "not a version: $version" ;; esac
  if [ -n "$removing" ]; then uninstall; return; fi
  check_system
  install_version
}

main "$@"
