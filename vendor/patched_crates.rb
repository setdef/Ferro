# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT-0
#++

require "digest"
require "fileutils"
require "open3"
require "tmpdir"

# Writes each crate Ferro patches into a gem's vendor folder
# (docs/contributors/design/repository.md, "A crate patched in vendor/").
#
# A gem's build runs it, so it is MIT-0, permissive whatever the gem's
# license, unlike the AGPL-3.0-or-later tooling in tasks/.
#
# The repository holds each patched crate once, as a git submodule at the
# crate's release tag, <tt>vendor/<crate></tt>, with Ferro's change beside
# it as <tt>vendor/<crate>.patch</tt>. #write puts the patched crate in a
# gem's <tt>vendor/<crate>_<gem></tt>. The folder is named for the gem
# because every gem compiles into one target directory during
# development, where Cargo tells path packages apart by their path within
# the workspace (test/tasks/test_shared_target.rb).
#
# git writes the folder from the submodule's commit, through a temporary
# index: it reads the commit's tree, applies the patch to that index,
# and checks the index out into the folder. So git writes the commit's
# bytes whatever a checkout's core.autocrlf, and an edit in the
# submodule's working tree never reaches the folder. In a checkout whose
# submodule is checked out, the commit is the submodule's HEAD. In a
# linked worktree, where <tt>git worktree add</tt> leaves the submodule's
# folder empty, it is the commit the worktree's index records, read from
# the main checkout's copy of the submodule, so a worktree needs no
# network.
#
# Beside the folder, <tt>vendor/<crate>_<gem>.stamp</tt> records the
# commit and the patch's SHA-256 that git wrote it from. #write leaves a
# folder whose stamp matches as it is, so Cargo, which tracks a path
# package's files by their times, compiles the crate again only after a
# change.
#
# Run as a script, it writes the patched crates into each gem folder it
# is given, or into every gem's, with nothing beyond Ruby's standard
# library:
#
#   ruby vendor/patched_crates.rb gems/url gems/idna
#
# === Example
#
#   PatchedCrates.new(root: Dir.pwd).write("gems/url") # => ["gems/url/vendor/magnus_url"]
class PatchedCrates
  # Raised when a crate cannot be written: its submodule is not checked
  # out, or its patch does not apply. The message says which, and what to
  # do.
  class Failure < StandardError; end

  # What a git hook sets for the commands it runs, which would point a git
  # started here at the hook's repository and index, as the pre-push hook's
  # rake would be (.githooks/pre-push), so every git here runs without
  # them.
  HOOK_ENV = %w[GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX].to_h { |name| [name, nil] }.freeze

  # One patched crate: its submodule, its patch, and where its source
  # comes from in this checkout.
  class Crate
    # The crate's name: its submodule's folder under vendor/.
    attr_reader :name

    # [root] The checkout's root.
    # [name] The crate's folder under vendor/.
    def initialize(root:, name:)
      @root = root
      @name = name
    end

    # The submodule's path, relative to the root.
    def submodule
      "vendor/#{@name}"
    end

    # The patch's path, relative to the root.
    def patch
      "vendor/#{@name}.patch"
    end

    # Whether this checkout can write the crate: its submodule is checked
    # out, or the main checkout has a copy of it.
    def available?
      !git_dir.nil?
    end

    # What the stamp of a folder written now records: the commit and the
    # patch's SHA-256.
    def stamp
      @stamp ||= "#{commit} #{Digest::SHA256.file(File.join(@root, patch)).hexdigest}\n"
    end

    # Writes the patched crate into +folder+, through +staging+, a folder
    # beside it that ends up renamed to it.
    def write(folder, staging)
      FileUtils.rm_rf(staging)
      FileUtils.mkdir_p(staging)
      Dir.mktmpdir("ferro-patched") do |tmp|
        index = { "GIT_INDEX_FILE" => File.join(tmp, "index") }
        git!(index, "read-tree", commit)
        applied, status = git(index, "apply", "--cached", "--whitespace=nowarn", File.join(@root, patch))
        raise Failure, "#{patch} does not apply to #{submodule} at #{commit}:\n#{applied}" unless status.success?

        git!(index, "-c", "core.autocrlf=false", "--work-tree", staging, "checkout-index", "--all", "--force")
      end
      FileUtils.rm_rf(folder)
      File.rename(staging, folder)
    end

    # The commit the crate comes from: the submodule's HEAD where it is
    # checked out, or else the one the superproject's index records.
    private def commit
      @commit ||= if checked_out?
        git!({}, "rev-parse", "--verify", "HEAD^{commit}").strip
      else
        recorded = run!("git", "ls-files", "--stage", "--", submodule, chdir: @root)[/\A160000 (\h+) /, 1]
        recorded or raise Failure, "#{submodule} is no submodule of #{@root}"
      end
    end

    # The git folder that holds the crate's commits, or +nil+ when this
    # checkout has none: the submodule's own, where it is checked out, or
    # else the main checkout's copy, under its common git folder.
    private def git_dir
      return @git_dir if defined?(@git_dir)

      @git_dir = if checked_out?
        run!("git", "rev-parse", "--absolute-git-dir", chdir: File.join(@root, submodule)).strip
      else
        common = run!("git", "rev-parse", "--path-format=absolute", "--git-common-dir", chdir: @root).strip
        copy = File.join(common, "modules", submodule)
        copy if File.directory?(copy)
      end
    end

    # Whether the submodule is checked out here: git writes a .git file or
    # folder into a submodule it checks out, and leaves the folder empty
    # otherwise.
    private def checked_out?
      File.exist?(File.join(@root, submodule, ".git"))
    end

    private def git!(env, *arguments)
      output, status = git(env, *arguments)
      raise Failure, "git #{arguments.join(' ')} failed for #{submodule}:\n#{output}" unless status.success?

      output
    end

    # Runs git on the git folder of the crate's commits, with +env+ added.
    private def git(env, *)
      directory = git_dir or raise Failure, "#{submodule} is not checked out: run git submodule update --init"
      Open3.capture2e(HOOK_ENV.merge(env), "git", "--git-dir", directory, *, chdir: @root)
    end

    private def run!(*command, chdir:)
      output, status = Open3.capture2e(HOOK_ENV, *command, chdir:)
      raise Failure, "#{command.join(' ')} failed in #{chdir}:\n#{output}" unless status.success?

      output
    end
  end

  # [root] The checkout's root, whose vendor/ holds each crate's submodule
  # and patch.
  def initialize(root:)
    @root = root
    @crates = Dir.glob("*.patch", base: File.join(root, "vendor")).sort.map do |patch|
      Crate.new(root:, name: File.basename(patch, ".patch"))
    end
  end

  # The names of the crates Ferro patches.
  def names
    @crates.map(&:name)
  end

  # Whether this checkout can write every patched crate (Crate#available?).
  def available?
    @crates.all?(&:available?)
  end

  # Brings each patched crate's folder in the gem at +gem_dir+ up to date,
  # and answers the folders it wrote, leaving out those whose stamp matched.
  def write(gem_dir)
    @crates.filter_map do |crate|
      folder = File.join(gem_dir, "vendor", "#{crate.name}_#{File.basename(gem_dir)}")
      stamp = "#{folder}.stamp"
      next if File.file?(File.join(folder, "Cargo.toml")) && File.file?(stamp) && File.binread(stamp) == crate.stamp

      FileUtils.rm_f(stamp)
      crate.write(folder, "#{folder}.partial")
      File.binwrite(stamp, crate.stamp)
      folder
    end
  end
end

if $PROGRAM_NAME == __FILE__
  root = File.expand_path("..", __dir__)
  gem_dirs = ARGV.empty? ? Dir.glob("gems/*/Cargo.toml", base: root).map { |path| File.dirname(path) } : ARGV
  begin
    crates = PatchedCrates.new(root:)
    gem_dirs.each do |gem_dir|
      crates.write(File.expand_path(gem_dir, root)).each { |folder| puts "Wrote #{folder}" }
    end
  rescue PatchedCrates::Failure => e
    abort "❌ #{e.message}"
  end
end
