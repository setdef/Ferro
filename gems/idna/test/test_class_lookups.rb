# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The gem's Ruby makes the deny list constants while it loads, so the suite
# never sees the first wrap of a deny list look a class up. A Ractor could
# still wrap the first one before that load ends, so <tt>Init_</tt> finds
# the class itself (docs/contributors/design/translation.md, "Ractors").
# This loads the extension alone, after the gems it runs on, and wraps the
# first deny list after it.
class TestClassLookups < Minitest::Test
  include IdnaSuite

  # The repository's root, which holds tasks/class_lookups.rb.
  REPOSITORY = File.expand_path("../..", ROOT)

  def test_wrapping_the_first_deny_list_looks_no_class_up
    child = <<~RUBY
      $LOAD_PATH.unshift(#{REPOSITORY.dump}, *#{LIBS.inspect})
      require "tasks/class_lookups"
      ClassLookups.watch
      #{NEEDED_FEATURES.map { |feature| "require #{feature.dump}" }.join("\n")}
      require "ferro/idna/version"
      dll_folders = Ferro::Std.const_get(:DllFolders)
      dll_folders.for_this_process.add(
        dll_folders.native_folder(File.join(#{LIBS.first.dump}, "ferro", "idna"), "ferro_idna",
          $LOAD_PATH.resolve_feature_path("ferro/idna/ferro_idna"))
      )
      require "ferro/idna/ferro_idna"
      ClassLookups.take
      Ferro::Idna.const_get(:Native).ascii_deny_list_constant(:URL)
      puts ClassLookups.take.size
    RUBY
    output, errors, status = Open3.capture3(UNBUNDLED, RbConfig.ruby, "-", stdin_data: child)

    assert_predicate status, :success?, errors
    assert_equal "0\n", output
  end
end
