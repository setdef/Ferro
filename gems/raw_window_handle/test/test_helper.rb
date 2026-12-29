# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "ferro/raw_window_handle"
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
DataMembers.watch("Ferro::RawWindowHandle")

# What the tests share: where the gem's files are, the folder the extension
# loaded from, raw-window-handle's structs, and a child Ruby. No test opens a
# window that anyone sees.
module HandleSuite
  # The platform the extension was built for, as its cfg decides.
  PLATFORM = Ferro::RawWindowHandle.const_get(:PLATFORM)

  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_raw_window_handle", "needs.yml")).keys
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

  # The folder the extension and raw-window-handle's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "raw_window_handle"), "ferro_raw_window_handle",
      $LOAD_PATH.resolve_feature_path("ferro/raw_window_handle/ferro_raw_window_handle"))

  # The file name of raw-window-handle's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_raw_window_handle_dylib\.(?:so|dylib|dll)\z/

  # The file name of raw-window-handle's shared library, as the build copied it
  # beside the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of raw-window-handle in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find raw-window-handle's shared library whatever the child
  # loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # A child runs outside Bundler: it needs only the gems' lib directories and
  # Ruby's own libraries.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # Load paths a child needs from the bundle: Fiddle, through
  # which the macOS tests make AppKit's windows, is a bundled gem in Ruby 4.0.
  BUNDLED_PATHS = %w[fiddle].flat_map { |name| Gem.loaded_specs[name]&.full_require_paths || [] }.freeze

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  RWH = Ferro::RawWindowHandle

  # Each window handle but AppKit's, with raw-window-handle's text for it
  # (raw-window-handle 0.6.2 src/lib.rs:121-209).
  WINDOWS = {
    RWH::UiKitWindowHandle.new(0x10, 0x20) => "UiKitWindowHandle { ui_view: 0x10, ui_view_controller: Some(0x20) }",
    RWH::OrbitalWindowHandle.new(0x10) => "OrbitalWindowHandle { window: 0x10 }",
    RWH::OhosNdkWindowHandle.new(0x10) => "OhosNdkWindowHandle { native_window: 0x10 }",
    RWH::XlibWindowHandle.new(5, 6) => "XlibWindowHandle { window: 5, visual_id: 6 }",
    RWH::XcbWindowHandle.new(5, 6) => "XcbWindowHandle { window: 5, visual_id: Some(6) }",
    RWH::WaylandWindowHandle.new(0x10) => "WaylandWindowHandle { surface: 0x10 }",
    RWH::DrmWindowHandle.new(5) => "DrmWindowHandle { plane: 5 }",
    RWH::GbmWindowHandle.new(0x10) => "GbmWindowHandle { gbm_surface: 0x10 }",
    RWH::Win32WindowHandle.new(-5, 6) => "Win32WindowHandle { hwnd: -5, hinstance: Some(6) }",
    RWH::WinRtWindowHandle.new(0x10) => "WinRtWindowHandle { core_window: 0x10 }",
    RWH::WebWindowHandle.new(5) => "WebWindowHandle { id: 5 }",
    RWH::WebCanvasWindowHandle.new(0x10) => "WebCanvasWindowHandle { obj: 0x10 }",
    RWH::WebOffscreenCanvasWindowHandle.new(0x10) => "WebOffscreenCanvasWindowHandle { obj: 0x10 }",
    RWH::AndroidNdkWindowHandle.new(0x10) => "AndroidNdkWindowHandle { a_native_window: 0x10 }",
    RWH::HaikuWindowHandle.new(0x10, 0x20) => "HaikuWindowHandle { b_window: 0x10, b_direct_window: Some(0x20) }",
  }.freeze

  # Each display handle, with raw-window-handle's text for it (src/lib.rs:274-343).
  DISPLAYS = {
    RWH::UiKitDisplayHandle.new => "UiKitDisplayHandle",
    RWH::AppKitDisplayHandle.new => "AppKitDisplayHandle",
    RWH::OrbitalDisplayHandle.new => "OrbitalDisplayHandle",
    RWH::OhosDisplayHandle.new => "OhosDisplayHandle",
    RWH::XlibDisplayHandle.new(0x10, 1) => "XlibDisplayHandle { display: Some(0x10), screen: 1 }",
    RWH::XcbDisplayHandle.new(0x10, 1) => "XcbDisplayHandle { connection: Some(0x10), screen: 1 }",
    RWH::WaylandDisplayHandle.new(0x10) => "WaylandDisplayHandle { display: 0x10 }",
    RWH::DrmDisplayHandle.new(-1) => "DrmDisplayHandle { fd: -1 }",
    RWH::GbmDisplayHandle.new(0x10) => "GbmDisplayHandle { gbm_device: 0x10 }",
    RWH::WindowsDisplayHandle.new => "WindowsDisplayHandle",
    RWH::WebDisplayHandle.new => "WebDisplayHandle",
    RWH::AndroidDisplayHandle.new => "AndroidDisplayHandle",
    RWH::HaikuDisplayHandle.new => "HaikuDisplayHandle",
  }.freeze

  APPKIT = RWH::AppKitWindowHandle.new(4242)

  # The name of raw-window-handle's variant that holds +handle+.
  private def variant_of(handle)
    handle.class.name[/::(\w+?)(?:Window|Display)Handle\z/, 1]
  end

  # Runs +script+ in a fresh Ruby with the gem loaded, and returns the value
  # its last expression writes as JSON to standard output. A child still
  # running after CHILD_LIMIT seconds is killed and the test fails. The child
  # reads its program from standard input, since Ruby on Windows expands the
  # wildcards and braces of its command line's arguments as a shell would
  # (gems/dirs/test/test_helper.rb says where).
  private def in_child(script)
    child = <<~RUBY
      require "ferro/raw_window_handle"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    includes = [*LIBS, *BUNDLED_PATHS].flat_map { |path| ["-I", path] }
    Open3.popen3(UNBUNDLED.merge("PATH" => HandleSuite.path_without_native), RbConfig.ruby, *includes, "-") do |stdin, stdout, stderr, thread|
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
