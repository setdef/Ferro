# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT-0
#++

require "digest"
require "fileutils"
require "open3"
require "tmpdir"

# Writes each crate Ferro patches into a gem's vendor folder, where the
# gem's Cargo.toml takes it with <tt>[patch.crates-io]</tt>
# (docs/contributors/design/repository.md, "A crate patched in vendor/").
#
# A gem's build runs it, so it is MIT-0, which a gem can carry with no
# notice, unlike the MIT tooling in tasks/.
#
# The repository holds each patched crate once, as a git submodule at the
# crate's release tag, <tt>vendor/<crate></tt>, with Ferro's change beside
# it as <tt>vendor/<crate>.patch</tt>. #write puts the patched crate in a
# gem's <tt>vendor/<crate>_<gem></tt>, which git ignores and the gemspec
# packages, for each gem whose Cargo manifests list that folder as a path,
# so which crates a gem takes is written once, where Cargo reads it. The folder is
# named for the gem because every gem compiles
# into one target directory during development, where Cargo tells path
# packages apart by their path within the workspace.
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
# Bundler's copy of a git source in <tt>vendor/cache</tt> keeps the
# submodule's files and drops every git folder, and Bundler installs from
# it with no git at all. There Patch applies the patch to a copy of the
# submodule's files instead. Ruby's standard library has nothing that
# applies a diff, and a gem that did would have to be installed before
# the gem it builds.
#
# Beside the folder, <tt>vendor/<crate>_<gem>.stamp</tt> records the
# commit, the patch, and the writer that wrote it (Crate#stamp). #write
# leaves a folder whose stamp matches as it is, so Cargo, which tracks a
# path package's files by their times, compiles the crate again only
# after a change.
#
# The Rakefile's crates:<gem> writes a gem's folders before a task runs
# Cargo on the gem, each gem's extconf.rb writes the gem's in a checkout,
# and the tasks that build a gem in a worktree of another commit write them
# there. Run as a script,
# as CI's job that builds the source gems runs it, it writes the patched
# crates into each gem folder it is given, or into every gem's, with
# nothing beyond Ruby's standard library:
#
#   ruby vendor/patched_crates.rb gems/magnus gems/time
#
# === Example
#
#   PatchedCrates.new(root: Dir.pwd).write("gems/magnus") # => ["gems/magnus/vendor/magnus_magnus"]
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

  # A patch as git diff writes it, applied to files on disk: each file's
  # hunks must match its lines where the hunk says, or nothing is changed.
  # A line matches whatever its line ending, so a checkout with CRLF takes
  # a patch written with LF, and each line the patch adds ends as the
  # file's first line does. It reads what Ferro's patches hold: changed,
  # new, and deleted text files.
  class Patch
    # A hunk: where it starts in the old file, and its old and new lines.
    Hunk = Data.define(:start, :old, :new)

    # [text] The patch. Lines before the first diff header are skipped, as
    # git apply skips them.
    # [name] What messages call the patch.
    def initialize(text, name:)
      @name = name
      @files = text.split(/^(?=diff --git )/).drop_while { |part| !part.start_with?("diff --git ") }.map do |part|
        parse(part)
      end
    end

    # Applies the patch to the files under +dir+.
    def apply(dir)
      changes = @files.to_h { |path, from, hunks| [path, changed(dir, path, from, hunks)] }
      changes.each do |path, lines|
        file = File.join(dir, path)
        if lines
          FileUtils.mkdir_p(File.dirname(file))
          File.binwrite(file, lines.join)
        else
          FileUtils.rm_f(file)
        end
      end
    end

    # The file's path, whether it existed before, and its hunks.
    private def parse(part)
      old_path = part[%r{^--- (?:a/(.+)|/dev/null)$}, 1]
      new_path = part[%r{^\+\+\+ (?:b/(.+)|/dev/null)$}, 1]
      raise Failure, "#{@name} changes whether a file ends in a newline, which this does not apply" if part.match?(/^\\ /)

      hunks = part.split(/^(?=@@ )/).drop(1).map do |hunk|
        header, *lines = hunk.lines
        start = header[/\A@@ -(\d+)/, 1].to_i
        old = lines.select { |line| line.start_with?(" ", "-") }.map { |line| line[1..].chomp }
        new = lines.select { |line| line.start_with?(" ", "+") }.map { |line| line[1..].chomp }
        Hunk.new(start:, old:, new:)
      end
      [new_path || old_path, !old_path.nil?, new_path && hunks]
    end

    # The file's lines once its hunks apply, or +nil+ for a file the patch
    # deletes.
    private def changed(dir, path, existed, hunks)
      return nil if hunks.nil?

      lines = existed ? File.binread(File.join(dir, path)).lines : []
      ending = lines.first.to_s.end_with?("\r\n") ? "\r\n" : "\n"
      offset = 0
      hunks.each do |hunk|
        at = [hunk.start - 1, 0].max + offset
        found = lines[at, hunk.old.size].to_a.map(&:chomp)
        raise Failure, "#{@name} does not apply to #{path} at line #{hunk.start}" unless found == hunk.old

        lines[at, hunk.old.size] = hunk.new.map { |line| line + ending }
        offset += hunk.new.size - hunk.old.size
      end
      lines
    rescue Errno::ENOENT
      raise Failure, "#{@name} changes #{path}, which is missing"
    end
  end

  # Where a patched crate differs from what a submodule alone gives, by the
  # submodule's name: +crate+, the crate's folder within the submodule, by
  # default its root, and +folder+, what each gem's folder of it is named
  # before <tt>_<gem></tt>, by default the submodule's name. time-macros is
  # a folder of time's repository.
  SETTINGS = {
    "time" => { crate: "time-macros", folder: "time_macros" },
  }.freeze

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
      @settings = SETTINGS.fetch(name, {})
    end

    # The folder a gem at +gem_dir+, relative to the root or absolute,
    # takes the crate from, relative to the gem, or +nil+ for a gem that
    # doesn't take it: one whose Cargo manifests, the workspace's and each
    # extension crate's, list no such path. The manifests of a gem that
    # uses another gem's copy list that gem's folder instead, as those of a
    # gem on ferro-magnus's library list <tt>vendor/magnus_magnus</tt>
    # (gems/magnus/docs/contributors/design.md, "magnus's path").
    def folder_for(gem_dir)
      dir = File.expand_path(gem_dir, @root)
      folder = "vendor/#{@settings.fetch(:folder, @name)}_#{File.basename(dir)}"
      path = %r{^[^#\n]*\bpath\s*=\s*"(?:\.\./)*#{Regexp.escape(folder)}"}
      named = Dir.glob(%w[Cargo.toml ext/*/Cargo.toml], base: dir).any? do |manifest|
        File.read(File.join(dir, manifest)).match?(path)
      end
      folder if named
    end

    # The crate's folder within its submodule, or +nil+ for its root.
    private def crate
      @settings[:crate]
    end

    # The submodule's path, relative to the root.
    def submodule
      "vendor/#{@name}"
    end

    # The patch's path, relative to the root.
    def patch
      "vendor/#{@name}.patch"
    end

    # Whether this checkout can write the crate: git has its commits, or
    # the submodule's files are there without them.
    def available?
      !git_dir.nil? || files?
    end

    # What the stamp of a folder written now records: the commit, or that
    # the submodule's files were the source, and the SHA-256 of the patch
    # and of this file, so a change to how it writes rewrites the folder.
    def stamp
      @stamp ||= "#{[git_dir ? commit : 'files', digest(File.join(@root, patch)), digest(__FILE__)].join(' ')}\n"
    end

    private def digest(path)
      Digest::SHA256.file(path).hexdigest
    end

    # Writes the patched crate into +folder+, through +staging+, a folder
    # beside it that ends up renamed to it.
    def write(folder, staging)
      FileUtils.rm_rf(staging)
      FileUtils.mkdir_p(staging)
      if git_dir
        write_commit(staging)
      elsif files?
        write_files(staging)
      else
        raise Failure, "#{submodule} is not checked out: run git submodule update --init"
      end
      FileUtils.rm_rf(folder)
      File.rename(staging, folder)
    end

    # Writes the submodule's commit, patched, into +staging+, with git. git
    # checks the whole commit out beside +staging+, since a symlink in the
    # crate may name a file outside it, and the crate's folder becomes
    # +staging+.
    private def write_commit(staging)
      tree = "#{staging}.tree"
      FileUtils.rm_rf(tree)
      FileUtils.mkdir_p(tree)
      Dir.mktmpdir("ferro-patched") do |tmp|
        index = { "GIT_INDEX_FILE" => File.join(tmp, "index") }
        git!(index, "read-tree", commit)
        directory = crate ? ["--directory=#{crate}"] : []
        applied, status = git(index, "apply", "--cached", "--whitespace=nowarn", *directory, File.join(@root, patch))
        raise Failure, "#{patch} does not apply to #{submodule} at #{commit}:\n#{applied}" unless status.success?

        git!(index, "-c", "core.autocrlf=false", "-c", "core.symlinks=false", "--work-tree", tree, "checkout-index",
          "--all", "--force")
        links = git!(index, "ls-files", "--stage").scan(/^120000 \h+ \d+\t(.+)$/).flatten
        links.select { |link| crate.nil? || link.start_with?("#{crate}/") }.each { |link| replace_link(tree, link) }
      end
      FileUtils.rm_rf(staging)
      File.rename(crate ? File.join(tree, crate) : tree, staging)
    ensure
      FileUtils.rm_rf(tree) if tree
    end

    # Puts the file a symlink in the commit names in the link's place, as
    # cargo package does: with core.symlinks off, git wrote the link as a
    # file that holds the name. A gem's files can't hold a link, since
    # RubyGems warns of one and Windows checks it out as text, and magnus
    # 0.10.0's magnus-macros/LICENSE is one.
    private def replace_link(staging, link)
      path = File.join(staging, link)
      target = File.expand_path(File.binread(path), File.dirname(path))
      unless target.start_with?("#{File.expand_path(staging)}/") && File.file?(target)
        raise Failure, "#{submodule}'s #{link} links to #{File.binread(path)}, which is no file in the crate"
      end

      File.binwrite(path, File.binread(target))
    end

    # Copies the submodule's files, patched, into +staging+, without git.
    # Reading a file through a symlink reads the file it names, so each
    # link arrives as that file, as git's way writes it.
    private def write_files(staging)
      source = File.join(@root, submodule, *crate)
      Dir.glob("**/*", File::FNM_DOTMATCH, base: source).each do |path|
        next if path == ".git" || path.start_with?(".git/") || !File.file?(File.join(source, path))

        FileUtils.mkdir_p(File.join(staging, File.dirname(path)))
        File.binwrite(File.join(staging, path), File.binread(File.join(source, path)))
      end
      Patch.new(File.binread(File.join(@root, patch)), name: patch).apply(staging)
    end

    # Whether the submodule's folder holds files besides a .git, as
    # Bundler's copy in vendor/cache does.
    private def files?
      dir = File.join(@root, submodule)
      File.directory?(dir) && Dir.children(dir).any? { |entry| entry != ".git" }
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
    # else the main checkout's copy, under its common git folder. A copy
    # with no git folders, or a machine without git, has none.
    private def git_dir
      return @git_dir if defined?(@git_dir)

      @git_dir = begin
        if checked_out?
          run!("git", "rev-parse", "--absolute-git-dir", chdir: File.join(@root, submodule)).strip
        else
          common = run!("git", "rev-parse", "--path-format=absolute", "--git-common-dir", chdir: @root).strip
          copy = File.join(common, "modules", submodule)
          copy if File.directory?(copy)
        end
      rescue Failure, SystemCallError
        nil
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

  # The folders the gem at +gem_dir+ takes its patched crates from, relative
  # to the gem.
  def folders(gem_dir)
    @crates.filter_map { |crate| crate.folder_for(gem_dir) }
  end

  # The submodule and the patch of each crate the gem at +gem_dir+ takes,
  # relative to the root: what its folders are written from.
  def sources(gem_dir)
    @crates.select { |crate| crate.folder_for(gem_dir) }.flat_map { |crate| [crate.submodule, crate.patch] }
  end

  # The stamp of each crate the gem at +gem_dir+ takes (Crate#stamp): what
  # #write would write its folders from now.
  def stamps(gem_dir)
    @crates.select { |crate| crate.folder_for(gem_dir) }.map(&:stamp)
  end

  # Brings each patched crate's folder in the gem at +gem_dir+ up to date,
  # and answers the folders it wrote, leaving out those whose stamp matched.
  def write(gem_dir)
    @crates.filter_map do |crate|
      relative = crate.folder_for(gem_dir) or next
      folder = File.join(gem_dir, relative)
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
