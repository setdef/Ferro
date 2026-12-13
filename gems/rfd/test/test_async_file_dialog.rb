# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require_relative "test_file_dialog"

# AsyncFileDialog wraps a FileDialog, as rfd's does
# (src/file_dialog.rs:209-212), and rfd's Debug shows it.
class TestAsyncFileDialog < Minitest::Test
  include RfdSuite

  private def dialog
    Ferro::Rfd::AsyncFileDialog.new
  end

  def test_a_new_dialog_wraps_a_default_file_dialog
    assert_equal "AsyncFileDialog { file_dialog: #{TestFileDialog::DEFAULT} }", dialog.debug
  end

  def test_every_setter_reaches_rfd
    configured = dialog
      .add_filter("text", ["txt"])
      .set_directory("docs")
      .set_file_name("notes.txt")
      .set_title("Open notes")
      .set_can_create_directories(false)
      .set_show_hidden_files(true)
      .set_format_label("Save as:")
      .set_parent(Parent.new(nil, nil))

    assert_equal 'AsyncFileDialog { file_dialog: FileDialog { filters: [Filter { name: "text", extensions: ' \
      '["txt"] }], starting_directory: Some("docs"), file_name: Some("notes.txt"), title: Some("Open notes"), ' \
      "parent: None, parent_display: None, can_create_directories: Some(false), show_hidden_files: Some(true), " \
      'format_label: Some("Save as:") } }', configured.debug
  end

  def test_each_setter_returns_the_dialog
    subject = dialog

    assert_same subject, subject.add_filter("a", ["b"])
    assert_same subject, subject.set_directory("d")
    assert_same subject, subject.set_file_name("f")
    assert_same subject, subject.set_title("t")
    assert_same subject, subject.set_can_create_directories(true)
    assert_same subject, subject.set_show_hidden_files(false)
    assert_same subject, subject.set_format_label("l")
    assert_same subject, subject.set_parent(Parent.new(nil, nil))
  end

  def test_a_copy_is_independent
    original = dialog.set_title("original")
    copy = original.dup.set_title("copy")

    assert_includes original.debug, 'title: Some("original")'
    assert_includes copy.debug, 'title: Some("copy")'
  end

  # Its setters replace the inner FileDialog rather than change it, so a
  # frozen dialog refuses them even though its inner one is not frozen.
  def test_a_frozen_dialog_refuses_its_setters
    [dialog.set_title("kept").freeze, dialog.set_title("kept").clone(freeze: true)].each do |frozen|
      assert_raises(FrozenError) { frozen.set_title("changed") }
      assert_raises(FrozenError) { frozen.add_filter("text", ["txt"]) }
      assert_raises(FrozenError) { frozen.set_show_hidden_files(true) }
      assert_raises(FrozenError) { frozen.set_format_label("l") }
      assert_includes frozen.debug, 'title: Some("kept")'
    end
  end

  def test_a_shareable_dialog_refuses_its_setters
    shared = Ractor.make_shareable(dialog.set_title("kept"))

    assert_raises(FrozenError) { shared.set_title("changed") }
    assert_includes shared.debug, 'title: Some("kept")'
  end

  # Only the portal backend panics on a NUL byte in a filter, so only that
  # build defines the test.
  if PORTAL
    def test_a_nul_byte_in_a_filter_is_refused_where_rfd_panics
      subject = dialog.add_filter("te\0xt", ["txt"])
      assert_raises(ArgumentError) { where_no_dialog_opens { subject.pick_file } }
    end
  end

  def test_inspect_stays_rubys
    assert_match(/\A#<Ferro::Rfd::AsyncFileDialog:0x\h+ /, dialog.inspect)
  end

  # rfd's async terminal methods take self (src/file_dialog.rs:315-382).
  # Where no dialog opens (where_no_dialog_opens) they start nothing until
  # the Future is polled, so the Future here is dropped unopened; where rfd
  # refuses first, on macOS from a Ruby thread with no running app and under
  # GTK4 without a display, the refusal uses the dialog up all the same.
  def test_a_terminal_method_uses_the_dialog_up
    subject = dialog.set_title("once")

    messages = where_no_dialog_opens do
      if REFUSES_WITHOUT_A_DESKTOP
        assert_raises(REFUSAL) { subject.pick_folder }
      else
        assert_instance_of Ferro::Rfd::Future, subject.pick_folder
      end
      %i[pick_file pick_files pick_folder pick_folders save_file debug].map do |call|
        assert_raises(IOError, call.to_s) { subject.public_send(call) }.message
      end
    end

    assert_equal ["Ferro::Rfd::AsyncFileDialog consumed by AsyncFileDialog#pick_folder"], messages.uniq
    assert_raises(IOError) { subject.set_title("again") }
    assert_raises(IOError) { subject.add_filter("text", ["txt"]) }
    assert_raises(IOError) { subject.set_directory("d") }
    assert_raises(IOError) { subject.set_file_name("f") }
    assert_raises(IOError) { subject.set_parent(Parent.new(nil, nil)) }
    assert_raises(IOError) { subject.set_can_create_directories(true) }
    assert_raises(IOError) { subject.set_show_hidden_files(true) }
    assert_raises(IOError) { subject.set_format_label("l") }
  end

  # A frozen dialog is not used up (docs/contributors/design/translation.md,
  # the consumed-value row), so each terminal method starts rfd's call, as
  # often as it is called; where rfd refuses, the refusal leaves it unused.
  def test_a_frozen_dialog_is_not_used_up
    [dialog.set_title("again").freeze, Ractor.make_shareable(dialog.set_title("again"))].each do |frozen|
      where_no_dialog_opens do
        %i[pick_file pick_files pick_folder pick_folders save_file pick_file].each do |call|
          if REFUSES_WITHOUT_A_DESKTOP
            assert_raises(REFUSAL, call.to_s) { frozen.public_send(call) }
          else
            assert_instance_of Ferro::Rfd::Future, frozen.public_send(call), call.to_s
          end
        end
      end

      assert_includes frozen.debug, 'title: Some("again")'
      assert_raises(FrozenError) { frozen.set_title("changed") }
    end
  end
end
