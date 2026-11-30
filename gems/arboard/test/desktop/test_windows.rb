# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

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
end
