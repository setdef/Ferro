# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require_relative "release"
require_relative "version_files"

# Replaces bundler/gem_tasks, whose v0.1.0 tags would collide between gems
# (docs/contributors/design/repository.md). release:<gem>:tag[X.Y.Z,COMMIT]
# tags a trunk commit for Cutter to release at the version the commit's CI
# run says it would release as, and pushes only the tag; agents may run it
# once the gate and CI pass for that commit. release:<gem> also tags and
# pushes the gem to RubyGems.org, and release:<gem>:push[version] pushes an
# already-tagged version there from a clean checkout of its tag; only the
# maintainer does either, and not yet.
namespace :release do
  FERRO_GEMS.each do |gem|
    release = lambda do |version = gem.written_version|
      stamp = -> (checkout) { VersionFiles.new(root: checkout, gem:).write!(GemVersion.parse(version)) }
      Release.new(root: Dir.pwd, name: gem.name, dir: gem.dir, version_file: gem.version_file, version:, scope: gem.short_name,
        stamp:)
    end

    desc "Tag #{gem.name}/vX.Y.Z, push it, and push the gem to RubyGems (maintainer only)"
    task gem.short_name do
      release.call.run!
    rescue Release::Failure => e
      abort "❌ #{e.message}"
    end

    namespace gem.short_name do
      desc "Tag a trunk commit #{gem.tag_prefix}X.Y.Z for Cutter and push only the tag (tag[0.2.0,COMMIT])"
      task :tag, [:version, :commit] do |_, args|
        raise Release::Failure, "name the version and the commit, as tag[0.2.0,COMMIT]" unless args[:version] && args[:commit]

        release.call(args[:version]).tag_commit!(args[:commit])
      rescue Release::Failure, ArgumentError => e
        abort "❌ #{e.message}"
      end

      desc "Push #{gem.name}'s tagged version to RubyGems (maintainer only; push[1.0.0-beta.1], default the version.rb one)"
      task :push, [:version] do |_, args|
        release.call(*args[:version]).push!
      rescue Release::Failure, VersionFiles::Failure, ArgumentError => e
        abort "❌ #{e.message}"
      end
    end
  end
end
