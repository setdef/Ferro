# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "bounded_child"
require "through_another_gem"
require_relative "test_builders"
require_relative "test_clipboard"
require_relative "test_ctrl_c"
require_relative "test_debug"
require_relative "test_error"
require_relative "test_gvl"
require_relative "test_gvl_linux"
require_relative "test_image_data"
require_relative "test_linux"
require_relative "test_macos"
require_relative "test_out_of_memory"
require_relative "test_platform"
require_relative "test_ractor"
require_relative "test_subclass"
require_relative "test_system_lock"
require_relative "test_text"
require_relative "test_waiting_write"
require_relative "test_windows"
require_relative "test_x11_clipboard_manager"

# The gem's tests of a real clipboard, run again through another gem's
# extension (ThroughAnotherGem), each on the system that defines its class.
%i[
  TestBuilders
  TestClipboard
  TestClipboardDebug
  TestClipboardError
  TestCtrlC
  TestGvl
  TestGvlLinux
  TestClipboardImageData
  TestLinuxClipboard
  TestMacosClipboard
  TestDesktopOutOfMemory
  TestClipboardPlatform
  TestRactor
  TestClipboardSubclass
  TestSystemLock
  TestText
  TestWaitingWrite
  TestWindows
  TestX11ClipboardManager
].each do |name|
  next unless Object.const_defined?(name)

  Object.const_set(:"#{name}ThroughAnotherGem", Class.new(Object.const_get(name)) { include ThroughAnotherGem })
end

# What crosses between ferro-arboard and another gem that both use the
# clipboard in one process.
class TestDesktopSharing < Minitest::Test
  include ClipboardSuite

  D = FerroArboardDependent

  # The wrapped clipboard has one type record, the library's
  # (docs/contributors/adr/010.md).
  def test_a_clipboard_that_either_gem_opened_is_one_the_other_uses
    theirs = D.open(Ferro::Arboard::Clipboard)
    D.set_text(clipboard.set, "through ferro-arboard's clipboard")
    assert_equal "through ferro-arboard's clipboard", theirs.get_text

    theirs.set_text("through the other gem's")
    assert_equal "through the other gem's", D.get_text(clipboard.get)
  end

  # Every setting this system's builders have, each of which a Set keeps
  # until its terminal method.
  private def settings_of_each_kind
    set = -> (*calls) { calls.inject(clipboard.set) { |builder, call| builder.public_send(*call) } }
    case PLATFORM
    when :linux
      kinds = Ferro::Arboard::LinuxClipboardKind
      [
        set[],
        set[[:clipboard, kinds::Primary]],
        set[[:clipboard, kinds::Secondary], [:wait]],
        set[[:wait_once]],
        set[[:exclude_from_history]],
]
    when :windows
      [set[], set[[:exclude_from_history]], set[[:exclude_from_monitoring]], set[[:exclude_from_cloud]]]
    else
      [set[], set[[:exclude_from_history]]]
    end
  end

  def test_a_set_crosses_with_its_settings_and_is_used_up
    settings_of_each_kind.each do |set|
      settings = set.__send__(:settings)
      back = D.pass_builder("Set", set)

      assert_instance_of Ferro::Arboard::Set, back
      assert_equal settings, back.__send__(:settings)
      assert_same clipboard, back.instance_variable_get(:@clipboard)
      error = assert_raises(IOError) { set.text("again") }
      assert_equal "Ferro::Arboard::Set consumed by Test#pass", error.message
    end
  end

  def test_a_get_and_a_clear_cross_and_are_used_up
    clipboard.set_text("crossed")
    get = clipboard.get

    assert_equal "crossed", D.pass_builder("Get", get).text
    assert_raises(IOError) { get.text }

    clear = clipboard.clear_with
    D.pass_builder("Clear", clear).default

    assert_raises(IOError) { clear.default }
    assert_no_text
  end

  def test_a_builder_already_used_up_is_refused_as_ferro_arboards_methods_refuse_it
    get = clipboard.get
    get.__send__(:consume, "Get#text")

    error = assert_raises(IOError) { D.get_text(get) }
    assert_equal "Ferro::Arboard::Get consumed by Get#text", error.message
  end

  if PLATFORM == :linux
    def test_a_get_crosses_with_its_selection
      kinds = Ferro::Arboard::LinuxClipboardKind
      get = D.pass_builder("Get", clipboard.get.clipboard(kinds::Primary))

      assert_equal :Primary, get.__send__(:settings)
    end

    # A deadline is an Instant in Rust and a reading of the clock in Ruby, so
    # one that crosses twice is the same but for the time each reading takes.
    def test_a_deadline_crosses
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      [now + 100, now - 100].each do |deadline|
        back = D.pass_builder("Set", clipboard.set.wait_until(deadline))

        assert_in_delta deadline, back.instance_variable_get(:@wait), 1
      end
    end
  end

  # Two calls at once crash the process on macOS and Windows unless both
  # take their turns at the one gate, whichever gem makes them
  # (gems/arboard/docs/contributors/design.md, "The system's lock"). Half of
  # these threads call through ferro-arboard, and half through the other gem,
  # each on a Clipboard of its own.
  def test_threads_of_two_gems_may_call_at_once
    script = <<~'RUBY'
      ours = lambda do |clipboard, i|
        clipboard.set_text("ours #{i}")
        clipboard.get_text
      end
      theirs = lambda do |clipboard, i|
        FerroArboardDependent.set_text(clipboard.set, "theirs #{i}")
        FerroArboardDependent.get_text(clipboard.get)
      end
      open = { ours => -> { Ferro::Arboard::Clipboard.new }, theirs => -> { FerroArboardDependent.open(Ferro::Arboard::Clipboard) } }
      threads = [ours, theirs, ours, theirs].map do |call|
        Thread.new do
          clipboard = open.fetch(call).()
          100.times do |i|
            call.(clipboard, i)
          rescue Ferro::Arboard::Error::ContentNotAvailable
            nil
          end
        end
      end
      threads.each(&:join)
      puts "finished"
    RUBY
    Dir.mktmpdir("ferro-two-gems") do |dir|
      path = File.join(dir, "child.rb")
      File.write(path, "require #{DependentExtension.loader.dump}\n#{script}")
      status, output = BoundedChild.run(RbConfig.ruby, "-I", File.join(ROOT, "lib"), path, limit: 30)

      assert_predicate status, :success?, output
      assert_equal "finished\n", output
    end
  end
end
