# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/idna"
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
DataMembers.watch("Ferro::Idna")

# What the idna tests share: the idna source the gem's Cargo.lock pins,
# whose own test data are the answer key, and a child Ruby for the
# Ractor tests on Windows.
module IdnaSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_idna", "needs.yml")).keys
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

  # The folder the extension and idna's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "idna"), "ferro_idna",
      $LOAD_PATH.resolve_feature_path("ferro/idna/ferro_idna"))

  # The file name of idna's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_idna_dylib\.(?:so|dylib|dll)\z/

  # The file name of idna's shared library, as the build copied it beside
  # the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of idna in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH,
  # where a child would find idna's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # The -I arguments that put LIBS on a child's load path.
  INCLUDES = LIBS.flat_map { |lib| ["-I", lib] }.freeze

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  Idna = Ferro::Idna
  Uts46 = Ferro::Idna::Uts46

  # The directory of the idna crate Cargo unpacked to build this gem, at
  # the version its Cargo.lock pins, so the tests read idna's own test data
  # at the version the gem binds. Cargo unpacks every crate it builds under
  # its home's <tt>registry/src</tt>; this reads it there, offline, rather
  # than through cargo metadata, which wants every platform's crates.
  def self.crate_dir
    @crate_dir ||= begin
      version = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "idna"\nversion = "([^"]+)"$/, 1]
      home = ENV.fetch("CARGO_HOME", File.join(Dir.home, ".cargo"))
      # A pattern treats backslashes as escapes, and a Windows CARGO_HOME
      # has them, so the home is the glob's base rather than its pattern.
      found = Dir.glob(File.join("registry", "src", "*", "idna-#{version}"), base: home).first
      (found && File.join(home, found)) ||
        raise("idna #{version} is not unpacked under #{home}; compile the gem first")
    end
  end

  # The contents of +name+ in idna's tests directory.
  def self.crate_test_file(name)
    File.read(File.join(crate_dir, "tests", name), encoding: "UTF-8")
  end

  # Names a deprecated constant quietly, since the tests run under -w.
  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  # The deprecated Config and Idna, named quietly.
  private def config_class
    quietly { Idna::Config }
  end

  private def idna_class
    quietly { Idna::Idna }
  end

  # The longest String this Ruby holds, or the first one past 32 bits where
  # its lengths are wider. Ruby 4.0 on Windows, where a C long is 32 bits,
  # builds none past 2**31 - 1 bytes, and ends the process in String#<<
  # onto one of exactly that length that another String shares, so a test of
  # that length is the test of the fault. A Ruby with 64-bit lengths has no
  # such limit, so the same test passes it 2**31, which it treats as any
  # other. Asking for a buffer of 2**62 bytes, more than any machine has,
  # raises RangeError at once on a Ruby whose lengths are 32 bits, and
  # NoMemoryError on one whose lengths are wider, before either allocates
  # anything. (A buffer of 2**31 bytes would cost 2 GiB that the process
  # keeps.)
  private def longest_string_size
    String.new(capacity: 2 ** 62)
    2 ** 31
  rescue RangeError
    (2 ** 31) - 1
  rescue NoMemoryError
    2 ** 31
  end

  # Ruby source for a String of +size+ bytes, binary or UTF-8, whose first
  # and last bytes are +byte+ and whose others are zero. String#* of one
  # zero byte takes a zeroed buffer from calloc and writes none of it (Ruby
  # v4.0.10 string.c:2608-2620), so on Linux a child holds almost none of a
  # String of 2 GiB made this way, where one of "a" holds all of it and
  # takes a second to fill, and only a copy the code under test writes
  # costs its length. Windows still counts the whole buffer against its
  # commit limit.
  private def long_string_source(size, byte, binary:)
    zero = binary ? '"\0".b' : '"\0"'
    "(#{zero} * #{size}).tap { |s| s.setbyte(0, #{byte}); s.setbyte(#{size - 1}, #{byte}) }"
  end

  # Runs +script+ in a fresh Ruby with the gem loaded, and returns the
  # value its last expression writes as JSON to standard output.
  #
  # The child reads its program from standard input, not from <tt>-e</tt>.
  # Ruby on Windows expands the wildcards and braces in its command-line
  # arguments as a shell would, the braces of a double-quoted argument
  # included (<tt>w32_cmdvector</tt> and <tt>cmdglob</tt>, Ruby v4.0.10
  # <tt>win32/win32.c:1597-1615</tt> and <tt>1685-1859</tt>, through
  # <tt>ruby_brace_expand</tt>, <tt>dir.c:3194-3250</tt>), so a script
  # that holds comma-separated braces would expand into patterns before
  # it ran a line.
  private def in_child(script)
    child = <<~RUBY
      require "ferro/idna"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    output, errors, status = Open3.capture3(UNBUNDLED, RbConfig.ruby, *INCLUDES, "-", stdin_data: child)
    raise "the child Ruby failed: #{errors}" unless status.success?

    JSON.parse(output)
  end

  # Seconds a child that holds a String of 2 GiB or less may run, before
  # TestWatchdog.exclusive_memory allows it longer.
  USUAL_CHILD_LIMIT_SECONDS = 40

  # Runs +script+ in a fresh Ruby that finds the gem through its load
  # path, and returns the value its last expression writes as JSON. The
  # child reads its program from standard input, as in_child does, and a
  # child still running after its limit is killed and the test fails. The
  # child holds gigabytes, so it runs under TestWatchdog.exclusive_memory.
  private def in_long_child(script)
    TestWatchdog.exclusive_memory(USUAL_CHILD_LIMIT_SECONDS) { |limit| run_long_child(script, limit) }
  end

  private def run_long_child(script, limit)
    child = <<~RUBY
      $LOAD_PATH.unshift(*#{LIBS.inspect})
      require "ferro/idna"
      require "json"
      Warning[:experimental] = false
      Warning[:deprecated] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED, RbConfig.ruby, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      timed_out = !thread.join(limit)
      Process.kill(:KILL, thread.pid) if timed_out
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{limit} s and was killed: #{messages}" if timed_out
      raise "the child Ruby failed: #{messages}" unless thread.value.success?

      JSON.parse(answer)
    end
  end
end
