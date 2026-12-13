# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The extension links ferro-runtime's shared library, which holds magnus and
# rb-sys for every Ferro gem's extension, in place of copies of its own
# (docs/contributors/adr/007.md), and finds it because ferro-runtime loaded
# it first (gems/runtime/docs/contributors/design.md, "A gem that links the
# library").
class TestLinking < Minitest::Test
  include UrlSuite

  # Runs +script+ in a fresh Ruby that finds the gem and ferro-runtime, with
  # +env+ added to its environment, and answers its standard output,
  # standard error, and status. On a Windows Ruby without RubyInstaller,
  # loading ferro-runtime here put its folder first on PATH, which the
  # child would inherit and find the library in, so the child's PATH goes
  # without it.
  private def run_child(script, env = {})
    native = File.join(RUNTIME_LIB, "ferro", "runtime").tr("\\", "/")
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject do |entry|
      entry.tr("\\", "/").downcase.start_with?(native.downcase)
    end
    Open3.capture3(UNBUNDLED.merge("PATH" => path.join(File::PATH_SEPARATOR), **env), RbConfig.ruby, "-I", LIB,
      "-I", RUNTIME_LIB, "-", stdin_data: script)
  end

  def test_the_extension_needs_the_runtimes_library_loaded_first
    _, errors, status = run_child(%(require "ferro/url/ferro_url"))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # glibc binds a library's functions as each is first called, so
  # LD_BIND_NOW has it bind every one as the extension loads: a symbol the
  # extension takes from the runtime's library under a name the library
  # doesn't export fails the load, where it would fail only at its first
  # call (ADR 007, item 5).
  def test_every_symbol_the_extension_takes_from_the_library_resolves_as_it_loads
    printed, errors, status = run_child(<<~RUBY, "LD_BIND_NOW" => "1")
      require "ferro/runtime"
      require "ferro/url/ferro_url"
      native = Ferro::Url.const_get(:Native)
      print native.url_as_str(native.url_parse("HTTPS://Example.COM/a/../b"))
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "https://example.com/b", printed
  end
end
