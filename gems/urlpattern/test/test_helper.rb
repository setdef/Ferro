# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/urlpattern"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "yaml"
require "tasks/class_lookups"
require "tasks/data_members"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Urlpattern")

# What the urlpattern tests share: short names for the gem's classes and
# the patterns they build.
module UrlpatternSuite
  # A different value for each component of a pattern or a result, so that
  # code that puts one component in another's place fails.
  DISTINCT_COMPONENTS = %i[protocol username password hostname port pathname search hash]
    .zip(%w[https user pass example.com 8080 /path q=1 frag]).to_h.freeze

  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_urlpattern", "needs.yml")).keys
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

  # The folder the extension and urlpattern's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "urlpattern"), "ferro_urlpattern",
      $LOAD_PATH.resolve_feature_path("ferro/urlpattern/ferro_urlpattern"))

  # The file name of urlpattern's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_urlpattern_dylib\.(?:so|dylib|dll)\z/

  # The file name of urlpattern's shared library, as the build copied it
  # beside the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of urlpattern in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH,
  # where a child would find urlpattern's shared library whatever the child
  # loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # The -I arguments that put LIBS on a child's load path.
  INCLUDES = LIBS.flat_map { |lib| ["-I", lib] }.freeze

  # A child runs outside Bundler: it needs only those lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  Pattern = Ferro::Urlpattern::UrlPattern
  Init = Ferro::Urlpattern::UrlPatternInit
  Input = Ferro::Urlpattern::UrlPatternMatchInput
  Options = Ferro::Urlpattern::UrlPatternOptions
  Error = Ferro::Urlpattern::Error

  # The directory of the urlpattern crate Cargo unpacked to build this gem,
  # at the version its Cargo.lock pins, so the tests read the crate's own
  # test data at the version the gem binds. Cargo unpacks every crate it
  # builds under its home's <tt>registry/src</tt>; this reads it there,
  # offline, rather than through cargo metadata, which wants every
  # platform's crates.
  def self.crate_dir
    @crate_dir ||= begin
      version = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "urlpattern"\nversion = "([^"]+)"$/, 1]
      home = ENV.fetch("CARGO_HOME", File.join(Dir.home, ".cargo"))
      # A pattern treats backslashes as escapes, and a Windows CARGO_HOME
      # has them, so the home is the glob's base rather than its pattern.
      found = Dir.glob(File.join("registry", "src", "*", "urlpattern-#{version}"), base: home).first
      (found && File.join(home, found)) ||
        raise("urlpattern #{version} is not unpacked under #{home}; compile the gem first")
    end
  end

  # An init with only the fields of +fields+ set.
  private def init(**fields)
    Init.default.with(**fields)
  end

  # The pattern for an init with only the fields of +fields+ set.
  private def pattern(options = Options.default, **fields)
    Pattern.parse(init(**fields), options)
  end

  # A match input for a URL's text.
  private def url_input(text)
    Input::Url.new(Ferro::Url::Url.parse(text))
  end

  # A match input for an init with only the fields of +fields+ set.
  private def init_input(**fields)
    Input::Init.new(init(**fields))
  end

  # Runs +script+ in a fresh Ruby with the gem loaded, and returns the
  # value its last expression writes as JSON to standard output. A child
  # still running after CHILD_LIMIT seconds is killed and the test fails,
  # so a deadlock fails rather than hangs.
  #
  # The child reads its program from standard input, not from <tt>-e</tt>.
  # Ruby on Windows expands the wildcards and braces in its command-line
  # arguments as a shell would (Ruby v4.0.10 <tt>win32/win32.c:1597-1615</tt>,
  # <tt>dir.c:3194-3250</tt>), so a script that holds comma-separated braces
  # would expand into patterns before it ran a line.
  private def in_child(script)
    child = <<~RUBY
      require "ferro/urlpattern"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED.merge("PATH" => UrlpatternSuite.path_without_native), RbConfig.ruby, *INCLUDES, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      timed_out = !thread.join(CHILD_LIMIT)
      Process.kill(:KILL, thread.pid) if timed_out
      # Both readers end at the end of the child's pipes, which the child's
      # exit or kill closes, so each is joined on every way out.
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{CHILD_LIMIT} s and was killed: #{messages}" if timed_out
      raise "the child Ruby failed: #{messages}" unless thread.value.success?

      JSON.parse(answer)
    end
  end
end
