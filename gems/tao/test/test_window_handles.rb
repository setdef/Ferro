# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The values a window's handles are, and the error tao's handle traits
# answer, with no window opened: the desktop tests open one
# (test/desktop/test_window_handles_run.rb).
class TestWindowHandles < Minitest::Test
  include TaoSuite

  HandleError = Ferro::Tao::HandleError

  # raw-window-handle's names, since a gem that takes a parent window
  # recognizes a handle by the name of the struct its class mirrors
  # (docs/contributors/design/repository.md, "Window handles between gems"),
  # and raw-window-handle has every variant on every system (0.6.2
  # src/lib.rs:100-110).
  CLASSES = %i[AppKitDisplayHandle AppKitWindowHandle WindowsDisplayHandle Win32WindowHandle].freeze

  def test_every_system_defines_the_handle_classes_tao_answers_on_any
    assert_equal CLASSES.sort, Ferro::Tao.constants.grep(/(?<!Error)Handle\z/).sort
  end

  def test_a_handle_is_a_frozen_value_equal_to_another_with_the_same_fields
    handle = Ferro::Tao::Win32WindowHandle.new(264_748, nil)

    assert_predicate handle, :frozen?
    assert_equal handle, Ferro::Tao::Win32WindowHandle.new(hwnd: 264_748, hinstance: nil)
    assert_equal [:hwnd, :hinstance], Ferro::Tao::Win32WindowHandle.members
    assert_equal [:window_number], Ferro::Tao::AppKitWindowHandle.members
    assert_empty Ferro::Tao::WindowsDisplayHandle.members
    assert_equal Ferro::Tao::AppKitDisplayHandle.new, Ferro::Tao::AppKitDisplayHandle.new
  end

  def test_handle_error_is_a_tao_error_with_a_class_for_each_variant
    assert_operator HandleError, :<, Ferro::Tao::Error
    assert_operator HandleError::NotSupported, :<, HandleError
    assert_operator HandleError::Unavailable, :<, HandleError
  end

  # raw-window-handle 0.6.2 src/lib.rs:381-389.
  def test_each_variant_has_the_crates_display_text
    assert_equal "the underlying handle cannot be represented using the types in this crate", HandleError::NotSupported.new.message
    assert_equal "the underlying handle is not available", HandleError::Unavailable.new.message
  end

  def test_a_variant_has_the_crates_debug_text
    assert_equal "NotSupported", HandleError::NotSupported.new.debug
    assert_equal "Unavailable", HandleError::Unavailable.new.debug
  end

  def test_the_native_layers_answer_becomes_the_variant
    assert_instance_of HandleError::Unavailable, HandleError.__send__(:answered, "Unavailable", "unused")
    assert_instance_of HandleError::NotSupported, HandleError.__send__(:answered, "NotSupported", "unused")
  end

  # raw-window-handle's HandleError is #[non_exhaustive] (src/lib.rs:346-348).
  def test_a_variant_the_gem_does_not_know_is_the_base_class_with_the_crates_text
    error = HandleError.__send__(:answered, "Other", "a new reason")

    assert_instance_of HandleError, error
    assert_equal "a new reason", error.message
  end

  def test_a_native_answer_is_the_handle_or_the_error
    window = Ferro::Tao::Window.allocate
    error = assert_raises(HandleError::Unavailable) { window.__send__(:handle_from, [:Err, "Unavailable", "text"], "WindowHandle") }

    assert_equal "the underlying handle is not available", error.message
  end
end
