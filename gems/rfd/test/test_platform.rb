# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# rfd compiles pick_file_or_folder and pick_files_or_folders only for
# macOS (src/file_dialog.rs:164-178, :341-355), so respond_to? answers
# truthfully.
class TestPlatform < Minitest::Test
  include RfdSuite

  MACOS_ONLY = %i[pick_file_or_folder pick_files_or_folders].freeze

  def test_the_macos_pickers_exist_only_on_macos
    [Ferro::Rfd::FileDialog.new, Ferro::Rfd::AsyncFileDialog.new].each do |dialog|
      MACOS_ONLY.each do |name|
        assert_equal PLATFORM == :macos, dialog.respond_to?(name), "#{dialog.class}##{name} on #{PLATFORM}"
      end
    end
  end

  # rfd's GTK3 backend starts its one GTK thread the first time a dialog is
  # asked for, and the thread reads DISPLAY when it first runs, which may be
  # after the test that started it has put the display back. A thread that
  # then finds Xvfb opens a real dialog, and the process exits under it
  # and crashes. So the core suite, which opens no dialog, has no display
  # from the start (test/desktop's tests run apart, with one).
  if GTK3
    def test_the_core_suite_has_no_display_for_gtk3s_thread
      assert_equal [nil, nil], [ENV["DISPLAY"], ENV["WAYLAND_DISPLAY"]]
    end
  end

  # The native layer refuses them elsewhere, so a call that bypasses the
  # builder cannot reach a method rfd lacks. On macOS the same call would show a
  # dialog, so only the other systems define the test.
  unless PLATFORM == :macos
    def test_the_native_layer_refuses_the_macos_pickers_elsewhere
      native = Ferro::Rfd.const_get(:Native)
      settings = [[], nil, nil, nil, nil, nil, nil, nil]

      MACOS_ONLY.each do |name|
        error = assert_raises(ArgumentError) { native.file_dialog(name, settings) }
        assert_equal "#{name} is not available on this platform", error.message
      end
    end
  end
end
