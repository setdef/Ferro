# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/dirs"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require "yaml"
require "tasks/class_lookups"
require "tasks/data_members"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Dirs")

# What the dirs tests share: the platform whose rules dirs follows, a way
# to change the environment dirs reads for one test, the folder the
# extension loaded from, and a child Ruby.
module DirsSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_dirs", "needs.yml")).keys
    .map { |name| name.sub("-", "/") }.freeze

  # The gem's lib directory, and those of the gems it requires at exact
  # versions, which it loads first, for child processes.
  LIBS = [
    File.join(ROOT, "lib"),
    *NEEDED_FEATURES.map { |feature| File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last) },
  ].freeze

  # The lib directory of the gem whose feature is +feature+, as
  # <tt>ferro/std</tt>.
  def self.lib_of(feature)
    LIBS.fetch(NEEDED_FEATURES.index(feature) + 1)
  end

  # The folder the extension loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "dirs"), "ferro_dirs",
      $LOAD_PATH.resolve_feature_path("ferro/dirs/ferro_dirs"))

  # The -I arguments that put LIBS on a child's load path.
  INCLUDES = LIBS.flat_map { |lib| ["-I", lib] }.freeze

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  Dirs = Ferro::Dirs

  # The rules dirs follows on this system: Windows' Known Folders, macOS's
  # Standard Directories, or, on every other system, the XDG
  # specifications (dirs 7.0.0 src/lib.rs:18-44).
  PLATFORM = case RbConfig::CONFIG["host_os"]
    when /mingw|mswin/ then :windows
    when /darwin/ then :macos
    else :xdg
  end

  # dirs's functions, in the order of dirs 7.0.0 src/lib.rs.
  FUNCTIONS = %i[
    home_dir
    cache_dir
    config_dir
    config_local_dir
    data_dir
    data_local_dir
    executable_dir
    preference_dir
    runtime_dir
    state_dir
    audio_dir
    desktop_dir
    document_dir
    download_dir
    font_dir
    picture_dir
    public_dir
    template_dir
    video_dir
].freeze

  # Runs the block with each variable of +changes+ set, or unset where its
  # value is +nil+, and puts every one back afterward. dirs reads the
  # process's environment, which Ruby's ENV writes.
  private def with_env(changes)
    saved = changes.keys.to_h { |name| [name, ENV.fetch(name, nil)] }
    changes.each { |name, value| ENV[name] = value }
    yield
  ensure
    saved&.each { |name, value| ENV[name] = value }
  end

  # Runs the block with a new, empty folder, which it removes afterward.
  private def in_folder(&)
    Dir.mktmpdir("ferro-dirs", &)
  end

  # Runs +script+ in a fresh Ruby with the gem loaded, with +env+ set in
  # its environment, and returns the value its last expression writes as
  # JSON to standard output.
  #
  # The child reads its program from standard input, not from <tt>-e</tt>.
  # Ruby on Windows expands the wildcards and braces in its command-line
  # arguments as a shell would, the braces of a double-quoted argument
  # included (<tt>w32_cmdvector</tt> and <tt>cmdglob</tt>, Ruby v4.0.10
  # <tt>win32/win32.c:1597-1615</tt> and <tt>1685-1859</tt>, through
  # <tt>ruby_brace_expand</tt>, <tt>dir.c:3194-3250</tt>), so a script
  # that holds comma-separated braces would expand into patterns before
  # it ran a line.
  private def in_child(script, env = {})
    child = <<~RUBY
      require "ferro/dirs"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    output, errors, status = Open3.capture3(UNBUNDLED.merge(env), RbConfig.ruby, *INCLUDES, "-", stdin_data: child)
    raise "the child Ruby failed: #{errors}" unless status.success?

    JSON.parse(output)
  end
end

# The toolchain every Ferro gem builds with, as ferro-std holds it.
require File.join(File.dirname(DirsSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")
