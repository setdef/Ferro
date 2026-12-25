#!/bin/sh
# Builds gems' precompiled Linux gems inside PyPA's manylinux_2_28 image
# (AlmaLinux 8, glibc 2.28), so their extensions run on every glibc from
# 2.28 on, the floor of the Ruby runtimes Fledge builds
# (docs/contributors/design/repository.md, "Builds").
#
#   .github/scripts/manylinux-gem.sh IMAGE GEMS [TAG]
#
# IMAGE is the image by digest, GEMS the short names of the gems to build,
# separated by spaces ("std rb_sys"), and TAG a release tag whose sources
# to build. One rake builds them all, so the precompiled gem of a gem that
# a listed gem needs, which that gem's build builds first
# (tasks/precompiled.rake), builds once. Run it from the repository's root
# once mise has installed the Ruby and Rust it pins. The image has neither,
# and both run there as they are, since jdx/ruby's Ruby and Rust's
# toolchains are built for glibc 2.17, so the container gets the checkout
# and the home folder at their own paths, and the tools' folders first on
# its PATH. It installs libclang and the headers the bundle compiles
# against from the image's repositories, and the bundle into a folder of
# the container's, where the gems' extensions compile against its glibc.
# It builds the other Rubies tasks/precompiled_rubies.yml lists for the
# platform from their source there too, into tmp/rubies, and each gem
# holds an extension compiled with each. The gems land in pkg/, as rake
# package:native puts them, and the build fails if an extension in any gem
# there needs a glibc symbol newer than 2.28.
# CONTAINER names the container tool: docker, unless set (podman).
set -eu

floor=GLIBC_2.28

if [ "${1:-}" = --inside ]; then
  gems=$2
  tag=${3:-}
  # zlib-devel is for the Rubies tasks/precompiled_rubies.rb builds from
  # source, whose zlib RubyGems needs to install a gem, and perl-IPC-Cmd and
  # perl-Time-Piece for the Configure of the OpenSSL it builds for them.
  dnf install --assumeyes --quiet clang-devel libffi-devel libyaml-devel zlib-devel perl-IPC-Cmd perl-Time-Piece
  # The checkout belongs to another user than the container's root.
  git config --global --add safe.directory '*'
  # A Ruby that mise installed carries a RubyGems plugin that runs `mise
  # reshim` after every gem install, and the plugin mise 2026.10.11 writes
  # raises when there is no mise, which stops bundle install. The container
  # has no mise and no shims to refresh, so an empty one stands in.
  stub=$(mktemp -d)
  printf '#!/bin/sh\nexit 0\n' > "$stub/mise"
  chmod +x "$stub/mise"
  # The REUSE tool, as the gate installs it (tasks/setup.rb, Setup::REUSE),
  # with the Python version mise.toml pins, which the image keeps under
  # /opt/python.
  reuse=$(sed -n 's/^  REUSE = "\(.*\)"$/\1/p' tasks/setup.rb)
  python=$(sed -n 's/^python = "\(.*\)"$/\1/p' mise.toml | tr -d .)
  test -n "$reuse" || { echo "manylinux-gem.sh: no REUSE pin in tasks/setup.rb" >&2; exit 1; }
  test -x "/opt/python/cp$python-cp$python/bin/python" || { echo "manylinux-gem.sh: no Python $python in the image" >&2; exit 1; }
  venv=$(mktemp -d)
  "/opt/python/cp$python-cp$python/bin/python" -m venv "$venv"
  "$venv/bin/python" -m pip install --quiet "$reuse"
  PATH="$stub:$TOOLS_PATH:$venv/bin:$PATH"
  BUNDLE_APP_CONFIG=/opt/bundle-config
  BUNDLE_PATH=/opt/bundle
  export PATH BUNDLE_APP_CONFIG BUNDLE_PATH
  ruby -v
  # The other Rubies the gem holds an extension for, built from source here,
  # against the image's glibc, into tmp/rubies.
  ruby tasks/precompiled_rubies.rb install
  bundle install --quiet
  set --
  for gem in $gems; do
    set -- "$@" "package:native:$gem[$tag]" "package:deliver:$gem"
  done
  bundle exec rake "$@"
  for package in pkg/ferro-*-linux-gnu.gem; do
    work=$(mktemp -d)
    tar -xOf "$package" data.tar.gz | tar -xzf - -C "$work"
    newest=$(find "$work" -name '*.so' -exec objdump -T {} + | grep -o 'GLIBC_[0-9][0-9.]*' | sort -uV | tail -n 1)
    rm -rf "$work"
    echo "$package needs $newest"
    if [ "$(printf '%s\n%s\n' "$floor" "$newest" | sort -V | tail -n 1)" != "$floor" ]; then
      echo "$package needs $newest, newer than $floor" >&2
      exit 1
    fi
  done
  # The container's root made pkg/, the gem, and the Rubies, which the
  # runner's user then could not write to or cache; give them, and the
  # folder of Cargo's output the job caches (FERRO_CARGO_TARGET, which the
  # build puts there when the job names one), to the checkout's owner.
  chown -R "$(stat -c %u:%g .)" pkg tmp/rubies ${FERRO_CARGO_TARGET:+"$FERRO_CARGO_TARGET"}
  exit 0
fi

image=$1
gems=$2
tag=${3:-}
tools_path=$(mise bin-paths ruby rust | paste -sd: -)
# Rust's proxies find their toolchain through these, as mise sets them.
eval "$(mise env --shell bash)"
set -- --env CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}" --env RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}"
[ -n "${RUSTUP_TOOLCHAIN:-}" ] && set -- "$@" --env RUSTUP_TOOLCHAIN="$RUSTUP_TOOLCHAIN"
# A worktree's .git is a file that names a folder elsewhere; the rake
# tasks read git, so the container gets that folder and the common one.
for dir in "$(git rev-parse --absolute-git-dir)" "$(git rev-parse --path-format=absolute --git-common-dir)"; do
  set -- "$@" --volume "$dir:$dir"
done
# The container's root would make tmp/, where the Rubies and the build's
# output go, and the runner's user could not then write the released gems'
# files into it (.github/scripts/release-files.sh).
mkdir -p tmp
exec "${CONTAINER:-docker}" run --rm \
  --volume "$PWD:$PWD" --workdir "$PWD" --volume "$HOME:$HOME" \
  --env HOME="$HOME" --env TOOLS_PATH="$tools_path" --env FERRO_CARGO_TARGET "$@" \
  "$image" sh "$PWD/.github/scripts/manylinux-gem.sh" --inside "$gems" "$tag"
