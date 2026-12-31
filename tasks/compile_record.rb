# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"

# What a strict compile of a gem read and what it left in the gem's lib, so
# that the next strict compile passes over the gem while neither has changed
# (docs/contributors/design/gate.md, "The gems a push doesn't change").
#
# It compares the bytes of files, not their times, since a file can change
# and keep an old time. Cargo compares times, so #date_changes gives each file
# that has changed the time of now.
class CompileRecord
  # The paths of a gem, relative to its folder, that its build reads: its
  # crates and extconf.rb, its patched crates, Cargo's files, and the Ruby of
  # ferro-std's lib that other gems' extconf.rb loads (gems/std/docs/contributors/design.md,
  # "The features a library was built with").
  INPUTS = %w[ext vendor .cargo Cargo.toml Cargo.lock lib/ferro/std/internal].freeze

  # The files outside a gem that every compile runs on.
  TOOLING = %w[Rakefile mise.toml tasks/cargo_output.rb tasks/compile.rake tasks/compile_record.rb tasks/ferro_extension_task.rb].freeze

  # The gems, not Ferro's, that write each Makefile and run it.
  BUILDERS = %w[rb_sys rake-compiler rake].freeze

  # The variables that extconf.rb, make, Cargo, or a crate's build script
  # reads.
  VARIABLES = /\A(?:AR|CC|CXX|CPP|RUBY|SDKROOT|DEVELOPER_DIR|CONFIGURE_ARGS|MACOSX_DEPLOYMENT_TARGET|\w*FLAGS|
    (?:CARGO|RUST|RB_SYS|BINDGEN|LIBCLANG|CLANG|PKG_CONFIG|MSYS|RI_DEVKIT)\w*)\z/x

  # A record of each of +gems+, which lists each gem after those it needs, as
  # FerroGem#with_needed does.
  def self.of(gems, root: Dir.pwd)
    listed, status = Open3.capture2("git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--",
      *gems.flat_map { |gem| INPUTS.map { |path| "#{gem.dir}/#{path}" } }, chdir: root)
    raise "git ls-files failed" unless status.success?

    files = listed.split("\0").uniq.sort.group_by { |path| path[%r{\Agems/[^/]+}] }
    patched = PatchedCrates.new(root:)
    built_on = digest(build_environment(root))
    gems.each_with_object({}) do |gem, records|
      needed = gem.needs.map { |need| records.fetch(need).inputs }
      read = files.fetch(gem.dir, []).to_h { |path| [path, digest_of(File.join(root, path))] }
      inputs = digest([built_on, gem.inspect, gem.test_hooks_config, gem.chosen_options, needed, patched.stamps(gem.dir), read])
      records[gem.short_name] = new(gem, inputs, read, root:)
    end.values
  end

  def self.digest(value)
    Digest::SHA256.hexdigest(JSON.generate(value))
  end

  # The SHA-256 of the file at +path+, or +nil+ where there is none, as for
  # one git tracks that is deleted.
  def self.digest_of(path)
    Digest::SHA256.file(path).hexdigest if File.file?(path)
  end

  # What a compile reads besides the gem's files and those of the gems it
  # needs.
  def self.build_environment(root)
    [
      root,
      RUBY_DESCRIPTION,
      RbConfig::CONFIG.sort,
      BUILDERS.map { |name| Gem.loaded_specs[name]&.full_name },
      TOOLING.map { |path| digest_of(File.join(root, path)) },
      ENV.select { |name, _| VARIABLES.match?(name) }.sort,
    ]
  end
  private_class_method :build_environment

  # The FerroGem.
  attr_reader :gem

  # The digest of everything the gem's compile reads.
  attr_reader :inputs

  # [gem] The FerroGem.
  # [inputs] The digest of everything the gem's compile reads.
  # [files] The gem's files among that, each with its digest.
  # [root] The repository's checkout.
  def initialize(gem, inputs, files, root:)
    @gem = gem
    @inputs = inputs
    @files = files
    @root = root
    @path = File.join(root, "tmp", "compiled", "#{gem.short_name}.json")
  end

  # Whether a strict compile read what one would read now, and what it left in
  # the gem's lib is still there.
  def current?
    kept["inputs"] == inputs && kept["outputs"] == outputs
  end

  # Gives each of the gem's files that changed since the recorded compile the
  # time of now, or each of its files when there is none, or when another
  # compile has written the gem's lib since. Then drops the record, so that a
  # compile that fails leaves none.
  def date_changes
    known = (kept["outputs"] == outputs) ? kept.fetch("files", {}) : {}
    changed = @files.reject { |path, digest| digest.nil? || known[path] == digest }.keys
    FileUtils.touch(changed.map { |path| File.join(@root, path) })
    FileUtils.rm_f(@path)
  end

  # Records the compile that has just passed.
  def write
    FileUtils.mkdir_p(File.dirname(@path))
    File.write(@path, JSON.generate({ inputs:, outputs:, files: @files }))
  end

  # The record of the last strict compile that passed, empty when there is
  # none, or when the file is cut short or in another form.
  private def kept
    @kept ||= File.file?(@path) ? Hash.try_convert(JSON.parse(File.read(@path))).to_h : {}
  rescue JSON::ParserError
    @kept = {}
  end

  # What the compile leaves in the gem's lib, each with its digest: the
  # extension, the shared libraries beside it, and the record of the library's
  # features. The Ruby files there are the gem's source.
  private def outputs
    Dir.glob("**/*", base: File.join(@root, gem.extension_dir)).sort.filter_map do |file|
      path = File.join(@root, gem.extension_dir, file)
      [file, CompileRecord.digest_of(path)] if File.file?(path) && !file.end_with?(".rb")
    end
  end
end
