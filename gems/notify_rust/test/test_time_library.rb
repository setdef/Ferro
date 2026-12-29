# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# On macOS the extension uses the library of time that ferro-time carries,
# which whoever installs ferro-time builds with large-dates or without, so the
# gem records what it was built against and compares it as it loads
# (gems/std/docs/contributors/design.md, "The features a library was built
# with"). The system is passed in, so each test runs on every system.
class TestTimeLibrary < Minitest::Test
  TimeLibrary = Ferro::NotifyRust.const_get(:TimeLibrary)
  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # Yields a folder that records +features+ as an extension's does.
  private def recording(features)
    Dir.mktmpdir("ferro-notify_rust-time") do |folder|
      LibraryFeatures.new("ferro-time", features).write(folder)
      yield folder
    end
  end

  def test_a_gem_built_against_another_build_of_ferro_time_says_to_install_it_again
    { [] => %w[large-dates], %w[large-dates] => [] }.each do |built, installed|
      recording(built) do |folder|
        error = assert_raises(LoadError) { TimeLibrary.check!(folder, host_os: "darwin25", installed:) }

        assert_includes error.message, "install ferro-notify_rust again, from source"
      end
    end
  end

  def test_the_build_of_ferro_time_the_gem_was_built_against_loads
    [[], %w[large-dates]].each do |features|
      recording(features) { |folder| assert_nil TimeLibrary.check!(folder, host_os: "darwin25", installed: features) }
    end
  end

  # Neither system's extension uses time, so neither has a record.
  def test_linux_and_windows_compare_nothing
    Dir.mktmpdir("ferro-notify_rust-time") do |folder|
      %w[linux-gnu mingw32].each { |host_os| assert_nil TimeLibrary.check!(folder, host_os:, installed: %w[large-dates]) }
    end
  end

  # A child Ruby in which ferro-time was built with the other choice than the
  # one this gem was built against requires the gem.
  def test_requiring_the_gem_compares_them_where_the_extension_uses_time
    other = Ferro::Time::FEATURES.empty? ? %w[large-dates] : []
    child = <<~RUBY
      require "ferro/time"
      Ferro::Time.__send__(:remove_const, :FEATURES)
      Ferro::Time.const_set(:FEATURES, #{other.inspect})
      begin
        require "ferro/notify_rust"
        puts "loaded"
      rescue LoadError => e
        puts e.message
      end
    RUBY
    paths = NotifySuite::LIBS.flat_map { |path| ["-I", path] }
    output, status = Open3.capture2e(NotifySuite::UNBUNDLED, RbConfig.ruby, *paths, "-", stdin_data: child)

    assert_predicate status, :success?, output
    assert_match (NotifySuite::PLATFORM == :macos) ? /install ferro-notify_rust again, from source$/ : /\Aloaded$/, output
  end

  # Ruby's LoadError for the missing extension then says what is wrong.
  def test_a_gem_with_no_extension_compares_nothing
    assert_nil TimeLibrary.check!(nil, host_os: "darwin25", installed: [])
  end
end
