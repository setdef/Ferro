# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require "test_helper"

# Requiring the gem loads its extension on macOS alone. Everywhere else it
# defines the gem's module and loads nothing more, so a gem that needs
# ferro-objc2_uniform_type_identifiers on macOS requires it with no condition.
# It tells the system from RbConfig's host_os, so the test of the other
# systems gives it theirs, and every system runs it.
class TestLoading < Minitest::Test
  include Objc2UniformTypeIdentifiersSuite

  # What a child Ruby on +host_os+ loads with the gem, beyond what it had
  # loaded: the gem's version, whether it has Native, and each file below a
  # gem's folder, by name.
  private def loaded_on(host_os)
    printed, errors, status = in_child(<<~RUBY, libs: [LIBS.first])
      RbConfig::CONFIG["host_os"] = #{host_os.dump}
      before = $LOADED_FEATURES.dup
      require "ferro/objc2_uniform_type_identifiers"
      puts Ferro::Objc2UniformTypeIdentifiers::VERSION, Ferro::Objc2UniformTypeIdentifiers.const_defined?(:Native), ($LOADED_FEATURES - before).map { |path| File.basename(path) }
    RUBY
    assert_predicate status, :success?, errors
    printed.lines(chomp: true)
  end

  # The child finds no other gem, so a require of one would fail.
  def test_where_no_ferro_gem_uses_objc2_uniform_type_identifiers_the_gem_is_its_module_alone
    %w[linux-gnu mingw32].each do |host_os|
      assert_equal [Ferro::Objc2UniformTypeIdentifiers::VERSION, "false", "version.rb", "objc2_uniform_type_identifiers.rb"], loaded_on(host_os), host_os
    end
  end

  def test_this_system_loads_the_extension_only_if_it_is_macos
    extensions = $LOADED_FEATURES.map { |path| File.basename(path) }.grep(/\Aferro_objc2_uniform_type_identifiers\./)

    assert_equal MACOS ? ["ferro_objc2_uniform_type_identifiers.bundle"] : [], extensions
    assert_equal MACOS, Ferro::Objc2UniformTypeIdentifiers.const_defined?(:Native, false)
  end

  def test_native_is_private_where_it_exists
    refute_includes Ferro::Objc2UniformTypeIdentifiers.constants, :Native
  end
end
