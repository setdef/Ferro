#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Keeps the precompiled gems this job built of each gem the run releases,
# for the release artifact. RELEASES lists the run's release tags, such as
# ferro-url/v0.16.0, and GEMS the gems this job built, in pkg/. Each
# released gem's files go to tmp/release/ in a folder named by the gem's
# tag prefix, ferro-url/, since a run for trunk that releases several gems
# publishes in each release only the files under its prefix (Cutter's
# docs/reference/release.md on its trunk, "Several packages from one
# run"); a run for a tag publishes them from there too, since it publishes
# every file of the artifact from any folder. It writes kept=true to GITHUB_OUTPUT
# when it kept a file, and kept=false when this job built no released gem.

set -euo pipefail

kept=false
for tag in $RELEASES; do
  prefix=${tag%%/v*}
  case " $GEMS " in
    *" ${prefix#ferro-} "*) ;;
    *) continue ;;
  esac
  shopt -s nullglob
  files=(pkg/"$prefix"-[0-9]*.gem)
  shopt -u nullglob
  if [ ${#files[@]} -eq 0 ]; then
    echo "release-files.sh: pkg/ holds no precompiled gem of $prefix, which this job built" >&2
    exit 1
  fi
  mkdir -p "tmp/release/$prefix"
  cp "${files[@]}" "tmp/release/$prefix/"
  kept=true
done
echo "kept=$kept" >> "$GITHUB_OUTPUT"
