# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A panic inside dirs that the gem has no text for. No input reachable
# from Ruby makes dirs panic that way, so the private Native hook
# panic_in_dirs makes one where dirs's functions run. It exists only in the
# repository's build (the test-hooks feature,
# .agents/skills/bind-crate/SKILL.md, Test hooks).
class TestPanic < Minitest::Test
  include DirsSuite

  NATIVE = Dirs.const_get(:Native)

  # dirs has no error type, so the gem defines no class for the panic and
  # raises what `raise "text"` raises, the class itself and no subclass.
  def test_a_panic_nobody_foresaw_raises_runtime_error_with_its_text
    error = assert_raises(RuntimeError) { NATIVE.__send__(:panic_in_dirs) }

    assert_instance_of RuntimeError, error
    assert_equal "dirs panicked: a panic the test hooks make", error.message
  end

  def test_the_gem_defines_no_error_class
    refute_includes Dirs.constants, :Error
  end
end
