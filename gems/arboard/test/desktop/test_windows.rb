# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

  # arboard's Windows code writes an image whose sizes fit 32 bits as it is
  # given, and for one at or above 2**32 writes a different image, panics, or
  # may abort the process, which a Ruby process cannot rescue, so the gem
  # refuses it and each shape runs in a child process
  # (dibv5_takes in ext/ferro_arboard/src/lib.rs). The PNG step
  # sees each size's low 32 bits, and flip_v (src/platform/windows.rs:267-289)
  # the full ones: it allocates a row of width * 4 bytes, and slices height
  # rows of it. A run of arboard alone wrote the 2 by 1 image for a width of
  # 2**32 + 2 and one row, panicked at windows.rs:284 for two rows of it, and
  # in flip_v's slices for a height past 2**32, and aborted for a row past the
  # address space.
  CHILD = <<~RUBY
    require "ferro/arboard"
    width, height, size = ARGV.map { |argument| Integer(argument) }
    bytes = size > 16 ? "\\xFF".b * size : "abcdefghijklmnop".byteslice(0, size)
    image = Ferro::Arboard::ImageData.new(width:, height:, bytes:)
    clipboard = Ferro::Arboard::Clipboard.new
    begin
      clipboard.set_image(image)
      read = clipboard.get_image
      puts "accepted \#{read.width}x\#{read.height}"
    rescue Ferro::Arboard::Error => error
      puts error.class
    end
  RUBY

  # How long a child may run before it is killed, in seconds, before the
  # lock's allowance: well under the watchdog's limit.
  CHILD_LIMIT = 40

  # The child's output and exit status, ended after the longer limit the
  # lock yields. A child can hold gigabytes, so it takes the lock that keeps
  # two such children, in any gem's tests, from running at once
  # (tasks/test_watchdog.rb), and the load of the machine stretches its page
  # faults (docs/contributors/design/gate.md, "Tests that hold gigabytes").
  private def run_child(*sizes)
    TestWatchdog.exclusive_memory(CHILD_LIMIT) { |limit| run_child_unlocked(limit, *sizes) }
  end

  private def run_child_unlocked(limit, *sizes)
    Dir.mktmpdir("ferro-arboard-child") do |dir|
      script = File.join(dir, "child.rb")
      File.write(script, CHILD)
      lib = File.expand_path("../../lib", __dir__)
      Open3.popen2e(RbConfig.ruby, "-I", lib, script, *sizes.map(&:to_s)) do |input, output, waiter|
        input.close
        Timeout.timeout(limit) { [output.read.strip, waiter.value] }
      rescue Timeout::Error
        Process.kill(:KILL, waiter.pid)
        flunk "the child outlived #{limit} seconds for #{sizes.inspect}"
      end
    end
  end

  {
    "one row of a width the PNG step truncates" => [(2 ** 32) + 2, 1, 8],
    "two rows of a width the PNG step truncates" => [(2 ** 32) + 2, 2, 16],
    "a width of 2**32" => [2 ** 32, 1, 0],
    "a height of 2**32" => [1, 2 ** 32, 0],
    "a height past 2**32" => [2, (2 ** 32) + 1, 8],
    "a height and a width past 2**32" => [(2 ** 32) + 1, (2 ** 32) + 1, 4],
    "a row past the address space" => [(2 ** 46) + 2, 1, 8],
    "a row longer than a Vec holds" => [(2 ** 61) + 2, 1, 8],
    "a row that overflows" => [(2 ** 62) + 2, 1, 8],
  }.each do |shape, sizes|
    define_method("test_#{shape.tr(' ', '_')}_is_refused_because_arboard_writes_another_image_or_stops") do
      output, status = run_child(*sizes)

      assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
      assert_equal "Ferro::Arboard::Error::ConversionFailure", output
    end
  end

  # The widest row a Ruby String can carry on Windows before Ruby 4.1, 2 GiB
  # less four bytes, which arboard writes as it is given. The buffer, its copy,
  # the PNG, flip_v's row, and the bitmap are each about 2 GiB, so it runs only
  # where the machine can commit them.
  def test_the_widest_row_a_string_can_carry_is_written_as_given
    skip "needs 16 GiB of commit; this machine has #{Win32Clipboard.available_commit / (2 ** 30)} GiB" if
      Win32Clipboard.available_commit < 16 * (2 ** 30)

    width = (2 ** 29) - 1
    output, status = run_child(width, 1, width * 4)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal "accepted #{width}x1", output
  end

  # Ruby 4.1's Strings on Windows hold 2 GiB and more, with a 64-bit length
  # where long is 32 bits; Ruby 4.0's stop at 2**31 - 1 bytes, the most a
  # 32-bit long holds, and building a longer one raises RangeError. Of those,
  # Ruby 4.0 copies only one of 2**31 - 2 bytes or fewer: String#b and
  # String#byteslice of one of 2**31 - 1 end the process, in Ruby itself
  # before any gem, as ImageData's frozen binary copy does. rb-sys's
  # compiled RSTRING_LEN returned that length as a long, so magnus read 2 GiB
  # as a negative length, and the copy of the bytes ended the process; and it
  # read 4 GiB and N bytes as N bytes. The copy of magnus each gem carries now
  # reads the length from the String itself
  # (docs/contributors/design/repository.md, "magnus and rb-sys on Ruby 4.1").
  # So each test below passes the longest String its Ruby can build, and what
  # the gem must answer for it, in place of a size the Ruby cannot reach.
  LONGEST_NARROW_STRING = (2 ** 31) - 2

  # Whether this Ruby's Strings are longer than a 32-bit long holds. Asking
  # for a buffer of 2**62 bytes, more than any machine has, raises RangeError
  # at once on a Ruby whose lengths are 32 bits, and NoMemoryError on one whose
  # lengths are wider, before either allocates anything. (A buffer of 2**31
  # bytes would cost 2 GiB that the process keeps.)
  private def wide_strings?
    String.new(capacity: 2 ** 62)
    true
  rescue RangeError
    false
  rescue NoMemoryError
    true
  end

  # Skips unless the machine can commit +copies+ times a String of +size+
  # bytes: a refused image needs the buffer and its copy, with room beside
  # them, and one written as given needs the buffer, its copy, the PNG,
  # flip_v's row, and the bitmap, as the widest row above has it.
  private def skip_without_commit_for(size, copies)
    needed = size * copies
    skip "needs #{needed / (2 ** 30)} GiB of commit; this machine has #{Win32Clipboard.available_commit / (2 ** 30)} GiB" if
      Win32Clipboard.available_commit < needed
  end

  # A row of 2 GiB, which arboard writes as it is given, as the widest row
  # above. Where Strings stop short of 2 GiB, the longest String is one byte
  # short of the row the 2 by 1 image's 4 bytes a pixel need, and the gem
  # refuses it for its byte count.
  def test_a_string_of_2_gib_is_written_as_given
    width = 2 ** 29
    size, expected, copies = if wide_strings?
      [width * 4, "accepted #{width}x1", 8]
    else
      [LONGEST_NARROW_STRING, "Ferro::Arboard::Error::ConversionFailure", 3]
    end
    skip_without_commit_for(size, copies)

    output, status = run_child(width, 1, size)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal expected, output
  end

  # A 2 by 1 image with 4 GiB more bytes than its 8, which the gem refuses on
  # Windows for its byte count, as for "too many bytes" in
  # test_image_data.rb, rather than drawing it from the first 8 bytes. The
  # buffer and its copy are each 4 GiB. Where Strings stop short of that, the
  # longest String stands in, which the gem refuses the same way.
  def test_a_string_past_4_gib_is_read_whole
    size = wide_strings? ? (2 ** 32) + 8 : LONGEST_NARROW_STRING
    skip_without_commit_for(size, 3)

    output, status = run_child(2, 1, size)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal "Ferro::Arboard::Error::ConversionFailure", output
  end
end
