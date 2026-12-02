# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "open3"
require "rbconfig"
require "timeout"
require "tmpdir"

if ClipboardSuite::PLATFORM == :windows
  require "fiddle/import"

  # The Win32 clipboard, read with Fiddle, for what arboard writes beside the
  # contents and no arboard API reads back.
  module Win32Clipboard
    extend Fiddle::Importer
    dlload "user32.dll", "kernel32.dll"
    extern "unsigned int RegisterClipboardFormatW(void*)"
    extern "int OpenClipboard(void*)"
    extern "int CloseClipboard()"
    extern "void* GetClipboardData(unsigned int)"
    extern "void* GlobalLock(void*)"
    extern "int GlobalUnlock(void*)"
    extern "int GlobalMemoryStatusEx(void*)"

    # The bytes of memory a process can still commit (MEMORYSTATUSEX's
    # ullAvailPageFile), which a request for more makes Rust abort on.
    def self.available_commit
      status = [64, 0, 0, 0, 0, 0, 0, 0, 0].pack("LLQ7")
      pointer = Fiddle::Pointer[status]
      GlobalMemoryStatusEx(pointer).nonzero? or raise "GlobalMemoryStatusEx failed"
      pointer[0, 64].unpack("LLQ7")[5]
    end

    # The DWORD the clipboard holds in the registered format +name+, or nil
    # when it holds none.
    def self.dword(name)
      format = RegisterClipboardFormatW("#{name}\0".encode(Encoding::UTF_16LE))
      OpenClipboard(nil).nonzero? or raise "OpenClipboard failed"
      begin
        memory = GetClipboardData(format)
        return if memory.to_i.zero?

        value = Fiddle::Pointer.new(GlobalLock(memory).to_i)[0, 4].unpack1("L")
        GlobalUnlock(memory)
        value
      ensure
        CloseClipboard()
      end
    end
  end
end

# The Windows exclusions (src/platform/windows.rs:845-880). Windows
# records them as clipboard formats no arboard API reads back, so these
# tests read them through the Win32 clipboard, and check that each option
# chains and the write still lands.
class TestWindows < Minitest::Test
  include ClipboardSuite

  def setup
    skip_unless_platform(:windows)
  end

  def test_each_exclusion_chains_and_the_text_lands
    set = clipboard.set

    assert_same set, set.exclude_from_monitoring
    assert_same set, set.exclude_from_cloud
    assert_same set, set.exclude_from_history
    set.text("excluded everywhere")
    assert_equal "excluded everywhere", clipboard.get_text
  end

  def test_a_consumed_set_refuses_every_exclusion
    set = clipboard.set
    set.text("once")

    %i[exclude_from_monitoring exclude_from_cloud exclude_from_history].each do |option|
      error = assert_raises(IOError, option.to_s) { set.public_send(option) }
      assert_equal "Ferro::Arboard::Set consumed by Set#text", error.message
    end
  end

  # Each exclusion puts a registered clipboard format beside the contents,
  # holding a DWORD of 0, which Windows reads to keep the contents out of
  # its history, its cloud clipboard, or every clipboard monitor
  # (src/platform/windows.rs:800-842). The test reads each format back
  # through the Win32 clipboard, with Fiddle.
  EXCLUSION_FORMATS = {
    exclude_from_history: "CanIncludeInClipboardHistory",
    exclude_from_cloud: "CanUploadToCloudClipboard",
    exclude_from_monitoring: "ExcludeClipboardContentFromMonitorProcessing",
  }.freeze

  def test_each_exclusion_writes_its_format_with_a_dword_of_zero
    EXCLUSION_FORMATS.each do |option, format|
      clipboard.set_text("plain")
      assert_nil Win32Clipboard.dword(format), "#{format} without #{option}"

      clipboard.set.public_send(option).text("excluded")

      assert_equal 0, Win32Clipboard.dword(format), "#{format} after #{option}"
      assert_equal "excluded", clipboard.get_text
    end
  end

  # What the guard lets through is what arboard's Windows code takes without
  # a panic or an abort, which a Ruby process cannot rescue, so each shape
  # runs in a child process (doc/contributors/design/gems/arboard.md, "The
  # image guard"). The PNG step sees each size's low 32 bits, and flip_v
  # (src/platform/windows.rs:267-289) the full ones: it allocates a row of
  # width * 4 bytes, and slices height rows of it, so with one row only the
  # allocation can fail, and a width of 2**32 + 2 is the 2 by 1 image the PNG
  # step sees. A run of arboard alone panicked at windows.rs:284 for two
  # rows of that width, and in flip_v's slices for a height past 2**32,
  # aborted for a row past the address space, and wrote the image for one row.
  CHILD = <<~RUBY
    require "ferro/arboard"
    width, height, size = ARGV.map { |argument| Integer(argument) }
    image = Ferro::Arboard::ImageData.new(width:, height:, bytes: "abcdefghijklmnop".byteslice(0, size))
    clipboard = Ferro::Arboard::Clipboard.new
    begin
      clipboard.set_image(image)
      read = clipboard.get_image
      puts "accepted \#{read.width}x\#{read.height}"
    rescue Ferro::Arboard::Error => error
      puts error.class
    end
  RUBY

  # The child's output and exit status, ended after a minute.
  private def run_child(*sizes)
    Dir.mktmpdir("ferro-arboard-child") do |dir|
      script = File.join(dir, "child.rb")
      File.write(script, CHILD)
      lib = File.expand_path("../../lib", __dir__)
      Open3.popen2e(RbConfig.ruby, "-I", lib, script, *sizes.map(&:to_s)) do |input, output, waiter|
        input.close
        Timeout.timeout(60) { [output.read.strip, waiter.value] }
      rescue Timeout::Error
        Process.kill(:KILL, waiter.pid)
        flunk "the child outlived a minute for #{sizes.inspect}"
      end
    end
  end

  {
    "two rows of a width the PNG step truncates" => [(2 ** 32) + 2, 2, 16],
    "a height past 2**32" => [2, (2 ** 32) + 1, 8],
    "a height and a width past 2**32" => [(2 ** 32) + 1, (2 ** 32) + 1, 4],
    "a row past the address space" => [(2 ** 46) + 2, 1, 8],
    "a row longer than a Vec holds" => [(2 ** 61) + 2, 1, 8],
    "a row that overflows" => [(2 ** 62) + 2, 1, 8],
  }.each do |shape, sizes|
    define_method("test_#{shape.tr(' ', '_')}_is_refused_where_arboard_panics_or_aborts") do
      output, status = run_child(*sizes)

      assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
      assert_equal "Ferro::Arboard::Error::ConversionFailure", output
    end
  end

  # The 16 GiB row arboard allocates for it is as much memory as the child
  # may commit, so it runs only where the machine can grant it.
  def test_one_row_of_a_width_the_png_step_truncates_is_written_as_arboard_writes_it
    skip "needs 17 GiB of commit; this machine has #{Win32Clipboard.available_commit / (2 ** 30)} GiB" if
      Win32Clipboard.available_commit < 17 * (2 ** 30)

    output, status = run_child((2 ** 32) + 2, 1, 8)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal "accepted 2x1", output
  end
end
