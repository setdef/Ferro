# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/time"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "yaml"
require "tasks/class_lookups"
require "tasks/data_members"
require "tasks/memory_limit"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Time")

# What the time tests share: shorthands for building values the way
# time's own tests do with its macros, the time source the gem's
# Cargo.lock pins, and a child Ruby for the Ractor tests on Windows.
module TimeSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_time", "needs.yml")).keys
    .map { |name| name.sub("-", "/") }.freeze

  # The gem's lib directory, and those of the gems it requires at exact
  # versions, which it loads first, for child processes.
  LIBS = [
    File.join(ROOT, "lib"),
    *NEEDED_FEATURES.map { |feature| File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last) },
  ].freeze

  # The -I arguments that put LIBS on a child's load path.
  INCLUDES = LIBS.flat_map { |lib| ["-I", lib] }.freeze

  # The lib directory of the gem whose feature is +feature+, as
  # <tt>ferro/std</tt>.
  def self.lib_of(feature)
    LIBS.fetch(NEEDED_FEATURES.index(feature) + 1)
  end

  # The folder the extension and time's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "time"), "ferro_time",
      $LOAD_PATH.resolve_feature_path("ferro/time/ferro_time"))

  # The file name of time's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_time_dylib\.(?:so|dylib|dll)\z/

  # The file name of time's shared library, as the build copied it beside
  # the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of time in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH,
  # where a child would find time's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  T = Ferro::Time
  Month = Ferro::Time::Month
  Weekday = Ferro::Time::Weekday
  Duration = Ferro::Time::Duration
  WellKnown = Ferro::Time::FormatDescription::WellKnown
  Iso8601 = Ferro::Time::FormatDescription::WellKnown::Iso8601

  # Whether the extension was built with time's large-dates, as an
  # installer chooses it (Ferro::Time::FEATURES), which ports time's
  # <tt>#[cfg(feature = "large-dates")]</tt> test branches.
  LARGE_DATES = Ferro::Time::FEATURES.include?("large-dates")

  # The last whole second after the epoch that a Windows SystemTime holds.
  # Windows counts i64 intervals of 100 ns from 1601 (std's
  # sys/time/windows.rs, SystemTime::MAX), which end in the year 30828,
  # 477,580,700 ns into this second.
  WINDOWS_LAST_SECOND = 910_692_730_085

  # Whether a SystemTime ends before the last date the build holds: on
  # Windows with large-dates, whose years reach 999,999. Then std refuses
  # a ::Time or a date past the year 30828 before time can.
  SYSTEM_TIME_ENDS_FIRST = Gem.win_platform? && LARGE_DATES

  # The directory of a crate Cargo unpacked to build this gem, time unless
  # +crate+ names another, at the version its Cargo.lock pins. Cargo
  # unpacks every crate it builds under its home's <tt>registry/src</tt>;
  # this reads it there, offline.
  def self.crate_dir(crate = "time")
    (@crate_dirs ||= {})[crate] ||= begin
      version = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "#{Regexp.escape(crate)}"\nversion = "([^"]+)"$/, 1]
      home = ENV.fetch("CARGO_HOME", File.join(Dir.home, ".cargo"))
      # A pattern treats backslashes as escapes, and a Windows CARGO_HOME
      # has them, so the home is the glob's base rather than its pattern.
      found = Dir.glob(File.join("registry", "src", "*", "#{crate}-#{version}"), base: home).first
      (found && File.join(home, found)) ||
        raise("#{crate} #{version} is not unpacked under #{home}; compile the gem first")
    end
  end

  # time's <tt>date!(year-month-day)</tt>.
  private def date(year, month, day)
    T::Date.from_calendar_date(year, Month.try_from(month), day)
  end

  # time's <tt>time!(hour:minute:second.nanosecond)</tt>. Not +time+,
  # which Minitest already uses.
  private def clock(hour, minute, second = 0, nanosecond = 0)
    T::Time.from_hms_nano(hour, minute, second, nanosecond)
  end

  # time's <tt>offset!(hours:minutes:seconds)</tt>.
  private def offset(hours, minutes = 0, seconds = 0)
    T::UtcOffset.from_hms(hours, minutes, seconds)
  end

  # time's <tt>datetime!(date time)</tt>, a PlainDateTime.
  private def datetime(year, month, day, hour = 0, minute = 0, second = 0, nanosecond = 0)
    date(year, month, day).with_hms_nano(hour, minute, second, nanosecond)
  end

  # time's <tt>datetime!(date time offset)</tt>, an OffsetDateTime.
  private def odt(year, month, day, hour, minute, second, nanosecond, offset_value)
    datetime(year, month, day, hour, minute, second, nanosecond).assume_offset(offset_value)
  end

  # time's <tt>utc_datetime!(date time)</tt>.
  private def utc(year, month, day, hour = 0, minute = 0, second = 0, nanosecond = 0)
    datetime(year, month, day, hour, minute, second, nanosecond).as_utc
  end

  # A version 3 format description.
  private def fd(text)
    T::FormatDescription.parse_owned(3, text)
  end

  # Runs the block with Ruby's deprecation warnings off, for a test that
  # uses a deprecated item on purpose, since the tests run under -w.
  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  # Asserts that the block warns, as a deprecated item does when Ruby's
  # deprecation warnings are on, with a message matching +pattern+, and
  # returns the block's value.
  private def assert_deprecated(pattern)
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    value = nil
    assert_output(nil, pattern) { value = yield }
    value
  ensure
    Warning[:deprecated] = deprecated
  end

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  # Runs +script+ in a fresh Ruby with the gem loaded, and returns the
  # value its last expression writes as JSON to standard output. A child still
  # running after +limit+ seconds is killed and the test fails. A child that
  # holds gigabytes has the longer limit TestWatchdog.exclusive_memory
  # yields.
  #
  # The child reads its program from standard input, not from <tt>-e</tt>.
  # Ruby on Windows expands the wildcards and braces in its command-line
  # arguments as a shell would, the braces of a double-quoted argument
  # included (<tt>w32_cmdvector</tt> and <tt>cmdglob</tt>, Ruby v4.0.10
  # <tt>win32/win32.c:1597-1615</tt> and <tt>1685-1859</tt>, through
  # <tt>ruby_brace_expand</tt>, <tt>dir.c:3194-3250</tt>), so a script
  # that holds comma-separated braces would expand into patterns before
  # it ran a line.
  private def in_child(script, env: {}, limit: CHILD_LIMIT)
    child = <<~RUBY
      require "ferro/time"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED.merge(env), RbConfig.ruby, *INCLUDES, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      timed_out = !thread.join(limit)
      Process.kill(:KILL, thread.pid) if timed_out
      # Both readers end at the end of the child's pipes, which the child's
      # exit or kill closes. popen3 closes the pipes when this block ends,
      # under a reader that has not read to the end, and Ruby reports that
      # reader's IOError, so each is joined on every way out.
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{limit} s and was killed: #{messages}" if timed_out
      raise "the child Ruby failed: #{messages}" unless thread.value.success?

      JSON.parse(answer)
    end
  end
end
