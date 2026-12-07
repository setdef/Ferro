#!/bin/sh
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Builds a gem's precompiled musl Linux gem inside the Alpine image that
# carries the Ruby Fledge builds with, then installs it into a container of
# the same image that has no compiler and no Rust, and loads it
# (docs/contributors/design/repository.md, "Precompiled gems").
#
#   .github/scripts/musl-gem.sh IMAGE GEM [TAG]
#
# IMAGE is the image by digest, GEM a gem's short name (url), TAG a release
# tag whose sources to build. Run it from the repository's root, on a
# machine of the architecture the gem is for. The image has Ruby (4.1.0
# preview 1, the one mise.toml pins) and nothing to compile with, so the
# build container installs Alpine's build packages and libclang for bindgen,
# the REUSE tool at the version tasks/setup.rb pins, which the gem's
# licensing check runs, into a virtual environment of Alpine's Python, and
# the Rust that mise.toml pins through rustup-init for the musl host,
# whose SHA-256 is pinned below, and builds the other Rubies
# tasks/precompiled_rubies.yml lists for the platform from their source,
# into tmp/rubies. The bundle goes into a folder of the
# container's. The container's home is a folder of the checkout's
# (tmp/musl-home-CPU, which .gitignore covers), never the machine's own:
# a musl rustup in the machine's ~/.cargo would replace the Rust that the
# machine's own steps run. The gem lands in pkg/, as rake package:native
# puts it.
# CONTAINER names the container tool: docker, unless set (podman).
set -eu

# rustup 1.29.3's rustup-init for each musl host, from
# https://static.rust-lang.org/rustup/archive/1.29.3/HOST/rustup-init.sha256.
rustup_version=1.29.3
rustup_sha256_x86_64=1552169aba2836777136ccff7a381e95c17233b5d8250cd5e10ae3cb971bfcfc
rustup_sha256_aarch64=956deacdc27ab82ae7ac821d5d3e9e95e4795d476d17efe99743bb8531ca1031

if [ "${1:-}" = --inside ]; then
  gem=$2
  tag=${3:-}
  cpu=$(uname -m)
  case "$cpu" in
    x86_64) rustup_sha256=$rustup_sha256_x86_64 ;;
    aarch64) rustup_sha256=$rustup_sha256_aarch64 ;;
    *) echo "musl-gem.sh: no rustup-init pinned for $cpu" >&2; exit 1 ;;
  esac
  rust=$(sed -n 's/^rust = "\(.*\)"$/\1/p' mise.toml)
  test -n "$rust" || { echo "musl-gem.sh: no Rust pin in mise.toml" >&2; exit 1; }
  # build-base, musl-dev, and linux-headers compile the C that the
  # bundle's gems and ferro-usage_lib's crates build; clang22-libclang is
  # libclang for bindgen, and clang22-headers clang's own headers, which
  # bindgen is given below (Ruby 4.0's headers include <stdckdint.h>
  # wherever Ruby's configure found GCC's); git is what the rake tasks and
  # the gemspecs read,
  # curl fetches rustup-init, python3 runs the REUSE tool, and zlib-dev
  # and perl build the zlib and the OpenSSL of the Rubies
  # tasks/precompiled_rubies.rb builds from source, which RubyGems needs to
  # install a gem.
  apk add --no-cache build-base musl-dev linux-headers git curl clang22-libclang clang22-headers libffi-dev yaml-dev python3 zlib-dev perl
  # The checkout belongs to another user than the container's root.
  git config --global --add safe.directory '*'
  # The REUSE tool, as the gate installs it (tasks/setup.rb, Setup::REUSE).
  reuse=$(sed -n 's/^  REUSE = "\(.*\)"$/\1/p' tasks/setup.rb)
  test -n "$reuse" || { echo "musl-gem.sh: no REUSE pin in tasks/setup.rb" >&2; exit 1; }
  venv=$(mktemp -d)
  python3 -m venv "$venv"
  "$venv/bin/python" -m pip install --quiet "$reuse"
  export CARGO_HOME="$HOME/.cargo" RUSTUP_HOME="$HOME/.rustup"
  if ! "$CARGO_HOME/bin/rustc" --version 2>/dev/null | grep -q "^rustc $rust "; then
    url=https://static.rust-lang.org/rustup/archive/$rustup_version/$cpu-unknown-linux-musl/rustup-init
    # rustup-init acts as the program its file is named for, so the file
    # is named rustup-init.
    download=$(mktemp -d)
    init=$download/rustup-init
    curl --proto '=https' --tlsv1.2 --fail --silent --show-error --location --max-time 300 --output "$init" "$url"
    echo "$rustup_sha256  $init" | sha256sum -c -
    chmod +x "$init"
    "$init" -y --no-modify-path --profile minimal --default-toolchain "$rust"
    rm -rf "$download"
  fi
  libclang=$(ls /usr/lib/libclang.so* /usr/lib/llvm*/lib/libclang.so* 2>/dev/null | head -n 1)
  test -n "$libclang" || { echo "musl-gem.sh: no libclang in the container" >&2; exit 1; }
  LIBCLANG_PATH=$(dirname "$libclang")
  # libclang searches no folder of clang's own headers here, so bindgen
  # gets the one clang22-headers installs.
  headers=$(find /usr/lib/llvm*/lib/clang -name stdckdint.h -path '*/include/*' | head -n 1)
  test -n "$headers" || { echo "musl-gem.sh: no clang headers in the container" >&2; exit 1; }
  BINDGEN_EXTRA_CLANG_ARGS="-isystem $(dirname "$headers")"
  export BINDGEN_EXTRA_CLANG_ARGS
  PATH="$CARGO_HOME/bin:$venv/bin:$PATH"
  BUNDLE_APP_CONFIG=/opt/bundle-config
  BUNDLE_PATH=/opt/bundle
  # Cargo asks rustc whether the target can build a cdylib before it runs
  # anything, with RUSTFLAGS alone, and rustup's musl toolchains link C
  # statically by default, which rustc refuses a cdylib for. rb_sys passes
  # the same flag to the compile, where it comes too late for that check.
  RUSTFLAGS="-C target-feature=-crt-static"
  export LIBCLANG_PATH PATH BUNDLE_APP_CONFIG BUNDLE_PATH RUSTFLAGS
  ruby -v
  rustc -vV
  # The other Rubies the gem holds an extension for, built from source here,
  # into tmp/rubies.
  ruby tasks/precompiled_rubies.rb install
  bundle install --quiet
  bundle exec rake "package:native:$gem[$tag]"
  bundle exec rake "package:deliver:$gem"
  # The container's root made pkg/, the gem, and the Rubies, which the
  # runner's user then could not write to or cache; give them, the
  # container's home, and the folder of Cargo's output the job caches
  # (FERRO_CARGO_TARGET, which the build puts there when the job names
  # one), to the checkout's owner.
  chown -R "$(stat -c %u:%g .)" pkg tmp/rubies "$HOME" ${FERRO_CARGO_TARGET:+"$FERRO_CARGO_TARGET"}
  exit 0
fi

# The same image with nothing added: Ruby, no compiler, no Rust, no git.
# RubyGems installs the gem as a user would on Alpine, and its files load,
# on each Ruby the gem holds an extension for.
if [ "${1:-}" = --bare ]; then
  gem=$2
  for tool in gcc cc cargo rustc git; do
    if command -v "$tool" > /dev/null; then
      echo "musl-gem.sh: $tool is on the bare container's PATH" >&2
      exit 1
    fi
  done
  set -- pkg/ferro-"$gem"-[0-9]*-linux-musl.gem
  test -f "$1" || { echo "musl-gem.sh: no musl gem of $gem in pkg/" >&2; exit 1; }
  package=$1
  # The image's Ruby, and each other Ruby the gem holds an extension for,
  # which the build container built into tmp/rubies, each with a GEM_HOME
  # of its own, since the checkout is read-only here.
  for ruby in "$(command -v ruby)" tmp/rubies/*/bin/ruby; do
    test -x "$ruby" || continue
    home=$(mktemp -d)
    GEM_HOME=$home GEM_PATH=$home "$ruby" -S gem install --local --no-document "$package"
    GEM_HOME=$home GEM_PATH=$home "$ruby" -e '
      spec = Gem::Specification.find_by_name("ferro-#{ARGV.fetch(0)}")
      files = Dir.glob("lib/**/*.rb", base: spec.gem_dir).sort.reject { |file| file.end_with?("/version.rb") }
      abort "ferro-#{ARGV.fetch(0)} has no files to load" if files.empty?
      files.each { |file| require File.join(spec.gem_dir, file) }
      puts "loaded #{files.size} files of #{spec.full_name} on Ruby #{RUBY_VERSION}, ABI #{RbConfig::CONFIG["ruby_version"]}"' "$gem"
  done
  exit 0
fi

image=$1
gem=$2
tag=${3:-}
runtime=${CONTAINER:-docker}
# A worktree's .git is a file that names a folder elsewhere; the rake
# tasks read git, so the container gets that folder and the common one.
# The container's home holds its git settings, rustup, and Cargo's
# downloads, kept between runs in the checkout, apart from the machine's.
home=$PWD/tmp/musl-home-$(uname -m)
mkdir -p "$home"
set --
for dir in "$(git rev-parse --absolute-git-dir)" "$(git rev-parse --path-format=absolute --git-common-dir)"; do
  set -- "$@" --volume "$dir:$dir"
done
"$runtime" run --rm \
  --volume "$PWD:$PWD" --workdir "$PWD" \
  --env HOME="$home" --env FERRO_CARGO_TARGET "$@" \
  "$image" sh "$PWD/.github/scripts/musl-gem.sh" --inside "$gem" "$tag"
exec "$runtime" run --rm --volume "$PWD:$PWD:ro" --workdir "$PWD" \
  "$image" sh "$PWD/.github/scripts/musl-gem.sh" --bare "$gem"
