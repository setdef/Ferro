# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust"
require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "socket"
require "rbconfig"
require "tmpdir"
require "yaml"
require "tasks/desktop"
require "tasks/class_lookups"
require "tasks/data_members"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::NotifyRust")

# Showing a notification needs a desktop's notification server, so most of
# these tests drive what runs without one: the builder, read back through
# notify-rust's fields and Debug text, the values, and the errors. On
# Linux, NotifySuite::Server starts a real server, dunst, on a private
# session bus, and the tests that show notifications use it.
module NotifySuite
  # The platform the extension was built for, as notify-rust's cfg decides.
  PLATFORM = Ferro::NotifyRust.const_get(:PLATFORM)

  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_notify_rust", "needs.yml")).keys
    .map { |name| name.sub("-", "/") }.freeze

  # The directory of the gem whose feature is +feature+, as
  # <tt>ferro/std</tt>.
  def self.dir_of(feature)
    File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last).delete_suffix("/lib")
  end

  # The lib directories a child needs to load the gem: its own, and those of
  # the gems it requires.
  LIBS = [ROOT, *NEEDED_FEATURES.map { |feature| dir_of(feature) }].map { |dir| File.join(dir, "lib") }.freeze

  # The folder the extension and notify-rust's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "notify_rust"), "ferro_notify_rust", $LOAD_PATH.resolve_feature_path("ferro/notify_rust/ferro_notify_rust"))

  # The file name of notify-rust's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_notify_rust_dylib\.(?:so|dylib|dll)\z/

  # The file name of notify-rust's shared library, as the build copied it
  # beside the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of notify-rust in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find notify-rust's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # A child runs outside Bundler: it needs only the lib directories of the
  # gem and of those it requires, and Ruby's own libraries.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # Load paths a child needs from the bundle: Fiddle, which the macOS
  # tests use to read AppKit, is a bundled gem in Ruby 4.0.
  BUNDLED_PATHS = %w[fiddle].flat_map { |name| Gem.loaded_specs[name]&.full_require_paths || [] }.freeze

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  # Whether this is macOS's default build, whose backend is
  # NSUserNotificationCenter: a build with preview-macos-un replaces it,
  # and its API (src/macos/mod.rs:5-41).
  NS = PLATFORM == :macos && !Ferro::NotifyRust::FEATURES.include?("preview-macos-un")

  # Whether this is macOS built with preview-macos-un, whose backend is
  # UNUserNotificationCenter (src/lib.rs:183-204).
  UN = PLATFORM == :macos && Ferro::NotifyRust::FEATURES.include?("preview-macos-un")

  # Whether this is Linux built with zbus, notify-rust's default z, which
  # alone compiles its async API there (src/notification.rs:547-565).
  ZBUS = PLATFORM == :linux && Ferro::NotifyRust::FEATURES.include?("z")

  # Whether this is Linux built with dbus-rs, notify-rust's d or d_vendored.
  DBUS_RS = PLATFORM == :linux && Ferro::NotifyRust::FEATURES.intersect?(%w[d d_vendored])

  # notify-rust deprecates Urgency on macOS, so naming the constant warns
  # there when Warning[:deprecated] is on, as it is under -w. The tests name
  # it through this, quietly.
  private def urgency
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    Ferro::NotifyRust.const_get(:Urgency)
  ensure
    Warning[:deprecated] = deprecated
  end

  # The script a child Ruby runs for a test, +script+ itself. A class that runs
  # the same tests another way, as test/through_another_gem.rb does, changes it
  # here.
  private def child_script(script)
    script
  end

  # Runs +script+ inside an application bundle (AppBundle).
  private def in_bundle(script)
    AppBundle.run(child_script(script))
  end

  # Runs +script+ in a fresh Ruby with the gem loaded, with +env+ added to
  # its environment, and returns the value its last expression writes as JSON to
  # standard output, and what it printed to standard error. A child still
  # running after CHILD_LIMIT seconds is killed and the test fails.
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
    script = child_script(script)
    child = <<~RUBY
      require "ferro/notify_rust"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    paths = [*LIBS, *BUNDLED_PATHS].flat_map { |path| ["-I", path] }
    Open3.popen3(UNBUNDLED.merge(env), RbConfig.ruby, *paths, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      timed_out = !thread.join(CHILD_LIMIT)
      Process.kill(:KILL, thread.pid) if timed_out
      # Both readers end at the end of the child's pipes, which the child's
      # exit or kill closes. popen3 closes the pipes when this block ends,
      # under a reader that has not read to the end, and Ruby reports that
      # reader's IOError, so each is joined on every way out.
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{CHILD_LIMIT} s and was killed: #{messages}" if timed_out
      raise "the child Ruby failed: #{messages}" unless thread.value.success?

      [JSON.parse(answer), messages]
    end
  end

  # A real notification server for the Linux tests: dunst, on a session bus
  # of the suite's own, drawing on an Xvfb display of the suite's own, so
  # nothing reaches the user's desktop. It needs dbus-daemon, dunst, and
  # Xvfb.
  module Server
    # The programs the server needs.
    PROGRAMS = %w[Xvfb dbus-daemon dunst dunstctl dbus-send].freeze

    class << self
      # Starts the bus and dunst, once, and points this process at them.
      # Returns why it cannot, or nil.
      def start
        return @missing if defined?(@missing)

        @missing = missing_reason
        launch unless @missing
        @missing
      end

      # Whether this process talks to the suite's bus, which #start points
      # it at.
      def running?
        !@address.nil? && ENV["DBUS_SESSION_BUS_ADDRESS"] == @address
      end

      # Runs +arguments+ against the suite's bus and returns its standard
      # output.
      def run(*arguments)
        output, status = Open3.capture2e(*arguments)
        raise "#{arguments.join(' ')} failed: #{output}" unless status.success?

        output
      end

      # Sends the signal +member+ of org.freedesktop.Notifications with
      # +arguments+ (dbus-send's typed arguments), as a server would. dunst
      # invokes an action other than the default only through its menu, so a
      # test sends a named action's ActionInvoked this way.
      def signal(member, *)
        run("dbus-send", "--session", "--type=signal", "/org/freedesktop/Notifications",
          "org.freedesktop.Notifications.#{member}", *)
      end

      # Sends an ActionInvoked signal of org.freedesktop.Notifications for
      # each id and action of +answers+, all in one write, as a server with
      # several to send at once does, where dbus-send sends one a process.
      # Returns the connection, which the caller closes once the signals
      # have arrived.
      def invoke_actions_at_once(answers)
        socket = UNIXSocket.new(@address[/path=([^,]+)/, 1])
        socket.write("\0AUTH EXTERNAL #{Process.uid.to_s.unpack1('H*')}\r\n")
        socket.gets
        socket.write("BEGIN\r\n#{hello}#{action_signals(answers).join}".b)
        socket
      end

      # The call that a connection's first message has to be.
      private def hello
        message(1, 1, [
          [1, "o", "/org/freedesktop/DBus"],
          [2, "s", "org.freedesktop.DBus"],
          [3, "s", "Hello"],
          [6, "s", "org.freedesktop.DBus"],
        ])
      end

      private def action_signals(answers)
        fields = [
          [1, "o", "/org/freedesktop/Notifications"],
          [2, "s", "org.freedesktop.Notifications"],
          [3, "s", "ActionInvoked"],
          [8, "g", "us"],
        ]
        answers.map.with_index(2) do |(id, action), serial|
          message(4, serial, fields, "#{[id, action.bytesize].pack('L<L<')}#{action}\0".b)
        end
      end

      # A D-Bus message of +type+ (the specification's "Message Protocol"),
      # little-endian, with its header +fields+, each a code, a signature,
      # and a value, and its +body+.
      private def message(type, serial, fields, body = "".b)
        header = fields.reduce("".b) { |bytes, field| "#{aligned(bytes)}#{header_field(*field)}".b }
        start = ["l", type, 0, 1, body.bytesize, serial, header.bytesize].pack("a1CCCL<L<L<")
        "#{aligned("#{start}#{header}".b)}#{body}".b
      end

      # A signature's length takes one byte, and a string's takes four.
      private def header_field(code, signature, value)
        length = [value.bytesize].pack((signature == "g") ? "C" : "L<")
        "#{[code, 1, signature, 0].pack('CCa1C')}#{length}#{value}\0".b
      end

      private def aligned(bytes)
        "#{bytes}#{"\0" * (-bytes.bytesize % 8)}".b
      end

      # How many match rules each connection on the bus has that name the
      # signal +member+ (dbus-daemon's Debug.Stats interface): a Hash of
      # unique name to count. Each wait adds its own.
      def match_rules(member)
        output = run("dbus-send", "--session", "--print-reply", "--dest=org.freedesktop.DBus",
          "/org/freedesktop/DBus", "org.freedesktop.DBus.Debug.Stats.GetAllMatchRules")
        output.split("dict entry(").drop(1).to_h do |entry|
          [entry[/string "(:[^"]+)"/, 1], entry.scan("member='#{member}'").size]
        end
      end

      # Whether some connection has more rules for +member+ than in
      # +before+, a Hash from #match_rules: a wait started listening. A
      # connection that closed meanwhile does not count.
      def listening_since?(member, before)
        match_rules(member).any? { |name, count| count > before.fetch(name, 0) }
      end

      # Ends the processes +pids+ with TERM and returns once each has
      # exited, a child of this process or not: dbus-daemon forks away with
      # --fork, so its parent is init, and it removes its socket as it
      # exits, which would race the removal of the folder that holds it.
      def terminate(*pids)
        pids.each do |pid|
          Process.kill(:TERM, pid)
        rescue Errno::ESRCH
          nil
        end
        pids.each { |pid| await_exit(pid) }
      end

      private def missing_reason
        absent = PROGRAMS.reject { |program| which(program) }
        absent.empty? ? nil : "needs #{absent.join(', ')}"
      end

      private def which(program)
        ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, program)) }
      end

      private def launch
        @dir = Dir.mktmpdir("notify-rust-test")
        Minitest.after_run { stop }
        display = start_display
        output = run("dbus-daemon", "--session", "--fork", "--print-address=1", "--print-pid=1",
          "--address=unix:path=#{@dir}/bus")
        @address, pid = output.lines.map(&:strip)
        @bus = Integer(pid)
        ENV["DBUS_SESSION_BUS_ADDRESS"] = @address
        config = File.join(@dir, "dunstrc")
        File.write(config, "[global]\n    idle_threshold = 0\n    history_length = 50\n")
        @dunst = spawn({ "DISPLAY" => display, "WAYLAND_DISPLAY" => nil }, "dunst", "-config", config,
          out: File::NULL, err: File.join(@dir, "dunst.log"))
        wait_for_dunst
      end

      # Starts Xvfb on a display number it chooses and reports, as
      # ferro-global_hotkey's suite does, and returns the display, such as
      # <tt>:3</tt>. dunst draws there, whatever display this process
      # runs under.
      private def start_display
        reader, writer = IO.pipe
        @xvfb = spawn("Xvfb", "-displayfd", writer.fileno.to_s, "-nolisten", "tcp",
          "-screen", "0", "640x480x24", writer => writer, :out => File::NULL, :err => File::NULL)
        writer.close
        number = reader.gets or raise "Xvfb did not report its display"
        reader.close
        ":#{number.strip}"
      end

      private def wait_for_dunst
        50.times do
          return if Ferro::NotifyRust.get_server_information.name == "dunst"
        rescue Ferro::NotifyRust::Error
          sleep 0.1
        end
        raise "dunst did not start: #{File.read(File.join(@dir, 'dunst.log'))}"
      end

      # Whether +pid+ is a process that has not exited. A zombie, which an
      # init that does not reap leaves, has.
      private def alive?(pid)
        Process.kill(0, pid)
        !File.read("/proc/#{pid}/stat").rpartition(") ").last.start_with?("Z")
      rescue Errno::ESRCH, Errno::ENOENT
        false
      end

      # Waits for +pid+ to exit: a child by waiting for it, any other
      # process by asking whether it is still there.
      private def await_exit(pid)
        Process.wait(pid)
      rescue Errno::ECHILD
        sleep 0.01 while alive?(pid)
      end

      private def stop
        terminate(*[@dunst, @bus, @xvfb].compact)
        FileUtils.remove_entry(@dir) if @dir
      end
    end
  end

  # An application bundle around this Ruby, signed ad hoc, inside which a script
  # reaches UNUserNotificationCenter, which serves only a process that is part
  # of one (gems/notify_rust/docs/contributors/design.md, "macOS with
  # preview-macos-un").
  #
  # The bundle holds a copy of the Ruby executable and a link to its
  # library: a load-relative Ruby looks for its library beside its
  # executable's folder, and a Ruby with a shared libruby finds it
  # through Contents/lib. Launch Services starts it (open -n -W), so the
  # notification center knows it; the script inherits this process's
  # environment and reports through a file, since open exits 0 whatever
  # the application did. macOS keeps a person's answer to the
  # notification request by bundle identifier, so every bundle has the
  # same one.
  module AppBundle
    # The bundle's identifier, which System Settings lists under NAME.
    IDENTIFIER = "com.setdef.ferro.notify-rust-tests"

    # The name System Settings shows for the bundle.
    NAME = "Ferro notify-rust tests"

    # How long a script may run inside the bundle, in seconds, before it
    # ends itself.
    LIMIT = 60

    # The bundle's Info.plist.
    PLIST = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0"><dict>
      <key>CFBundleIdentifier</key><string>#{IDENTIFIER}</string>
      <key>CFBundleExecutable</key><string>ruby</string>
      <key>CFBundleName</key><string>#{NAME}</string>
      <key>CFBundlePackageType</key><string>APPL</string>
      <key>CFBundleVersion</key><string>1</string>
      <key>CFBundleShortVersionString</key><string>1.0</string>
      <key>LSUIElement</key><true/>
      </dict></plist>
    XML

    class << self
      # Runs +script+ inside a new bundle with the gem loaded and returns
      # the value its last expression writes as JSON. Fails the test with what
      # the script raised or printed when it reports nothing.
      def run(script)
        Dir.mktmpdir("ferro-notify_rust-app") do |dir|
          app = build(dir)
          result = File.join(dir, "result")
          File.write(File.join(dir, "script.rb"), script)
          File.write(File.join(dir, "runner.rb"), runner(dir, result))
          paths = [*LIBS, *BUNDLED_PATHS].flat_map { |path| ["-I", path] }
          launched = system("open", "-n", "-W", "--stdout", File.join(dir, "out"), "--stderr", File.join(dir, "err"),
            app, "--args", *paths, File.join(dir, "runner.rb"))
          report(dir, result, launched)
        end
      end

      private def build(dir)
        app = File.join(dir, "#{NAME}.app")
        contents = File.join(app, "Contents")
        FileUtils.mkdir_p(File.join(contents, "MacOS"))
        FileUtils.cp(RbConfig.ruby, File.join(contents, "MacOS", "ruby"))
        File.symlink(RbConfig::CONFIG.fetch("libdir"), File.join(contents, "MacOS", "lib"))
        File.symlink(RbConfig::CONFIG.fetch("libdir"), File.join(contents, "lib"))
        File.write(File.join(contents, "Info.plist"), PLIST)
        output, status = Open3.capture2e("codesign", "--force", "--sign", "-", app)
        raise "codesign failed: #{output}" unless status.success?

        app
      end

      private def runner(dir, result)
        <<~RUBY
          Thread.new { sleep #{LIMIT}; File.write(#{"#{result}.late".dump}, "past #{LIMIT} s"); exit!(9) }
          begin
            require "ferro/notify_rust"
            require "json"
            value = eval(File.read(#{File.join(dir, 'script.rb').dump}), TOPLEVEL_BINDING)
            File.binwrite(#{result.dump}, JSON.generate(["ok", value]))
          rescue Exception => e
            File.binwrite(#{result.dump}, JSON.generate(["raised", e.class.name, e.message, e.backtrace]))
          end
        RUBY
      end

      private def report(dir, result, launched)
        unless File.exist?(result)
          printed = %w[out err].map { |name| File.join(dir, name) }.select { |path| File.exist?(path) }.map { |path| File.read(path) }
          late = File.exist?("#{result}.late") ? " (it ran past #{LIMIT} s)" : ""
          raise "the bundle reported nothing#{late}; open #{launched ? 'succeeded' : 'failed'}: #{printed.join}"
        end
        kind, *rest = JSON.parse(File.binread(result))
        raise "the script raised #{rest[0]}: #{rest[1]}\n#{Array(rest[2]).first(8).join("\n")}" unless kind == "ok"

        rest.first
      end
    end
  end

  # Starts the Linux notification server, and fails the test when the
  # machine lacks a program it needs: Linux's setup installs them
  # (docs/contributors/design/setup.md, "Linux packages without root"), so a
  # missing one is a broken setup, which a skip would hide.
  private def require_server
    missing = Server.start
    flunk "the notification server #{missing}" if missing
  end
end

# Showing a notification shows it on this session, so only the desktop
# tests, in test/desktop/, do it (docs/contributors/design/gate.md, "The
# tripwire"). On Linux a notification goes to the session bus the process
# names, and a test may show one once NotifySuite::Server has pointed the
# process at the suite's own bus, whose dunst draws on the suite's own
# Xvfb.
NotifySuite::DESKTOP = [
  [Ferro::NotifyRust::Notification, :show, "Notification#show shows a notification on this session"],
  [Ferro::NotifyRust::Notification, :show_async, "Notification#show_async shows a notification on this session"],
  [Ferro::NotifyRust::Notification, :show_async_at_bus, "Notification#show_async_at_bus shows a notification on this session"],
  [Ferro::NotifyRust::Notification, :show_debug, "Notification#show_debug shows a notification on this session"],
  [Ferro::NotifyRust::NotificationHandle.singleton_class, :new, "NotificationHandle.new shows a notification on this session"],
  [NotifySuite::AppBundle.singleton_class, :run, "NotifySuite::AppBundle.run launches an application on this session"],
].select { |owner, name, _| owner.method_defined?(name) }.freeze
NotifySuite::DESKTOP.each do |owner, name, what|
  next Desktop.guard(owner, name, what) if owner == NotifySuite::AppBundle.singleton_class

  Desktop.guard(owner, name, what) { NotifySuite::Server.running? }
end
