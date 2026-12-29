# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require File.join(File.dirname(KdlSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")

# Another Ferro gem's extension, built in a workspace of its own against
# kdl's shared library with the features ferro-kdl records, and kept in a
# folder without it, loads once ferro-kdl is loaded and fails without it: the
# system's loader gives it the copy ferro-kdl put in the process, and it
# calls kdl's code there. It takes each value ferro-kdl made as kdl's, and
# ferro-kdl takes those it makes. Where ferro-kdl was built with other
# features than the extension, requiring it raises before the extension
# loads (gems/kdl/docs/contributors/design.md, "A gem that uses ferro-kdl").
# test/fixtures/dependent stands for that gem.
class TestSharing < Minitest::Test
  include KdlSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # The library crates a gem that uses ferro-kdl writes into its folder, as
  # its extconf.rb writes them, each from the gem that carries it: the
  # crate's folder there, and the folder it goes to. Every gem ferro-kdl
  # requires carries one, but ferro-std; ferro-magnus carries the patched
  # magnus too.
  LIBRARY_CRATES = NEEDED_FEATURES.drop(1).zip(LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(KdlSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_kdl_core") => "ext/ferro_kdl_core",
    File.join(ROOT, "ext", "ferro_kdl_dylib") => "ext/ferro_kdl_dylib"
  ).freeze

  # The folder of the fixture's gem, built once for the whole class, which is
  # removed when the tests end.
  def self.dependent
    @dependent ||= build_dependent(Dir.mktmpdir("ferro-kdl-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as such a gem's extconf.rb builds its extension: with ferro-std's
  # toolchain, with std as a shared library in every crate, the dylibs among
  # them, and with the features the installed ferro-kdl records, which it
  # records in turn beside the extension. rb-sys's build script binds the
  # headers of this Ruby. Answers the folder that holds the extension, the
  # record, and the Ruby file that loads them.
  def self.build_dependent(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    workspace = File.join(dir, "dependent")
    FileUtils.cp_r(FIXTURE, workspace)
    LIBRARY_CRATES.each do |source, folder|
      FerroRbSysLibraryCrate.new(source:, folder:).write(workspace)
    end
    features = LibraryFeatures.installed("ferro-kdl", ROOT)
    toolchain = FerroStdToolchain.of
    env = UNBUNDLED.merge("RUSTFLAGS" => "-C prefer-dynamic", "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, features, workspace, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    install(toolchain, features, dir)
  end

  # Puts the extension the build left under +dir+ in a folder of its own,
  # with the record of +features+ and the Ruby file that loads them.
  def self.install(toolchain, features, dir)
    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "gem").tap do |folder|
      FileUtils.mkdir_p(folder)
      FileUtils.cp(built, File.join(folder, "dependent.#{RbConfig::CONFIG['DLEXT']}"))
      FileUtils.cp(File.join(FIXTURE, "ferro_kdl_dependent.rb"), folder)
      features.write(folder)
    end
  end

  # The Cargo command that builds the fixture's copy in +workspace+ into
  # +dir+ with +features+, linked as extconf.rb links the gem's extension,
  # for the target it builds for. The crates come from Cargo's cache, where
  # the gem's own compile put them.
  def self.cargo_command(toolchain, features, workspace, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(workspace, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    options = features.cargo_features.flat_map { |feature| ["--features", feature] }
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *options, *target, "--", *toolchain.rustc_args]
  end

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, kdl, and the crates below them, which can take longer than the
  # test watchdog gives one test.
  dependent

  # Runs +script+ in a child Ruby that requires each of +features+ first,
  # and answers its standard output, standard error, and status.
  private def load_in_child(*features, script:)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    Open3.capture3(UNBUNDLED.merge("PATH" => KdlSuite.path_without_native), RbConfig.ruby, *INCLUDES, "-",
      stdin_data: "#{requires}\n#{script}")
  end

  # The file a gem that uses ferro-kdl is required by, in +folder+.
  private def loader(folder = TestSharing.dependent)
    File.join(folder, "ferro_kdl_dependent.rb")
  end

  # What +script+ prints in a child that loads the fixture's gem.
  private def printed(script)
    output, errors, status = load_in_child(loader, script: "K = Ferro::Kdl\nD = FerroKdlDependent\n#{script}")

    assert_predicate status, :success?, errors
    output
  end

  def test_the_extension_calls_kdl_s_code_on_a_document_ferro_kdl_made
    assert_equal "a b", printed(%(print D.names(K::KdlDocument.parse("a 1; b 2")).join(" ")))
  end

  # Each value, by its type's name in kdl, taken by the extension as kdl's
  # value and made again: equal, where kdl compares the type, and with the
  # same class and Debug text, which prints every field.
  def test_every_value_crosses_and_comes_back_with_every_field
    different = printed(<<~'RUBY')
      # A comment nobody reads
      text = "(t)a 1 {\n  b k=(u)\"two\" /* c */ // d\n}\n"
      document = K::KdlDocument.parse(text)
      node = document.get("a")
      entry = node.children.get("b").entries.first
      builder = K::FormatConfig.builder.indent_level(2).indent("\t").no_comments(true)
      config = K::FormatConfig.default.tap { |each| each.indent = "\t"; each.entry_autoformate_keep = true }
      diagnostic = K::KdlDiagnostic.new(input: "é ab", span: 3...5, message: "m", label: nil, help: "h", severity: :Advice)
      error = K::KdlError.new(input: "other", diagnostics: [diagnostic, diagnostic.with(input: "x", span: 0...1, severity: :Warning)])
      misread = begin
        K::De.from_str([:map, :string, :u16], "port \"x\"")
      rescue K::De::Error => e
        e
      end
      unparsed = begin
        K::De.from_str("node 1.")
      rescue K::De::Error => e
        e
      end
      values = {
        "KdlDocument" => [document, node.children, K::KdlDocument.new],
        "KdlNode" => [node, K::KdlNode.new("n")],
        "KdlEntry" => [entry, K::KdlEntry.new(2**100)],
        "KdlIdentifier" => [node.name, K::KdlIdentifier.from("a b")],
        "KdlValue" => ["s", 2**100, -0.5, Float::INFINITY, true, nil].map { |value| K::KdlValue.from(value) },
        "NodeKey" => [K::NodeKey.from("k"), K::NodeKey.from(3)],
        "KdlDocumentFormat" => [K::KdlDocumentFormat.new(leading: "l", trailing: "t")],
        "KdlNodeFormat" => [K::KdlNodeFormat.new(*"a".."h")],
        "KdlEntryFormat" => [K::KdlEntryFormat.new(*"a".."h", true), entry.format],
        "FormatConfig" => [config],
        "FormatConfigBuilder" => [builder],
        "KdlDiagnostic" => [diagnostic],
        "KdlError" => [error],
        "De::Error" => [misread, unparsed, K::De::Error.new("mine")],
        "Se::Error" => [K::Se::Error.new("mine")],
      }
      compared = %w[KdlDocument KdlNode KdlEntry KdlIdentifier KdlValue NodeKey KdlError]
      values.each do |name, each|
        each.each do |value|
          back = D.pass(name, value)
          same = [back.class, back.debug] == [value.class, value.debug]
          same &&= back == value if compared.include?(name)
          same &&= back.message == value.message if value.is_a?(Exception)
          same &&= [back.span, back.diagnostic.debug] == [value.span, value.diagnostic.debug] if name == "De::Error" && value.span
          puts "#{name}: #{value.debug} came back as #{back.debug}" unless same
        end
      end
      print "done"
    RUBY

    assert_equal "done", different
  end

  # kdl gives no way to build a de::Error from a span and a label, so what
  # crosses for a Marshal copy is serde's custom error of its message.
  def test_a_marshal_copy_of_a_de_error_crosses_with_its_message_alone
    crossed = printed(<<~RUBY)
      begin
        K::De.from_str("port 80.")
      rescue K::De::Error => e
        back = D.pass("De::Error", Marshal.load(Marshal.dump(e)))
        print [back.message == e.message, back.span, back.debug == K::De::Error.new(e.message).debug].inspect
      end
    RUBY

    assert_equal "[true, nil, true]", crossed
  end

  def test_a_value_of_another_class_raises_type_error
    names = %w[KdlDocument KdlValue NodeKey KdlEntryFormat FormatConfig KdlError De::Error]
    messages = printed(<<~RUBY)
      #{names.inspect}.each do |name|
        D.pass(name, 7)
      rescue TypeError => e
        puts e.message
      end
    RUBY

    assert_equal names.map { |name| "wrong argument type Integer (expected Ferro::Kdl::#{name})\n" }.join, messages
  end

  def test_a_builder_that_build_used_up_raises_io_error
    assert_equal "Ferro::Kdl::FormatConfigBuilder consumed by build",
      printed('b = K::FormatConfig.builder; b.build; begin; D.pass("FormatConfigBuilder", b); rescue IOError => e; print e.message; end')
  end

  # An error kdl returns to the extension reaches Ruby as the exception
  # ferro-kdl raises for the same input.
  def test_kdl_s_errors_are_the_exceptions_ferro_kdl_raises
    same = printed(<<~'RUBY')
      caught = lambda do |&call|
        call.call
      rescue K::KdlError, K::De::Error, K::Se::Error => e
        [e.class, e.message, e.debug]
      end
      print caught.call { D.parse("node 1.") } == caught.call { K::KdlDocument.parse("node 1.") }, " "
      print caught.call { D.numbers("a \"x\"") } == caught.call { K::De.from_str([:map, :string, :u16], "a \"x\"") }, " "
      print caught.call { D.unwritable } == caught.call { K::Se.to_string(:u8, 7) }
    RUBY

    assert_equal "true true true", same
  end

  # The extension's kdl is the one ferro-kdl was installed with, so its parse
  # falls back to KDL 1 where ferro-kdl's does.
  def test_the_extension_runs_with_ferro_kdl_s_option_set
    expected = Kdl::FEATURES.include?("v1-fallback") ? KdlDocument.parse("node true").to_s : "KdlError"

    assert_equal expected, printed('begin; print D.parse("node true"); rescue K::KdlError; print "KdlError"; end')
  end

  # A Ruby thread's stack holds about 160 levels of a parse
  # (gems/kdl/docs/contributors/design.md, "Stack overflow").
  def test_the_extension_reads_a_document_deeper_than_a_ruby_thread_s_stack
    script = <<~RUBY
      text = "a {" * 10_000 + "}" * 10_000
      document = D.parse(text)
      print document.to_s == text, D.names(document), D.text(document) == text
    RUBY

    assert_equal %(true["a"]true), printed(script)
  end

  def test_a_panic_in_the_extension_s_call_raises_the_gem_s_error
    assert_equal "Ferro::Kdl::Error: kdl panicked: boom",
      printed('begin; D.panicking; rescue StandardError => e; print [e.class, e.message].join(": "); end')
  end

  # The call ends only once another Ruby thread has run, so it hangs, and
  # the test watchdog ends the test, if the call holds the GVL.
  def test_other_threads_run_while_the_extension_s_call_does
    assert_equal "ended", printed('t = Thread.new { D.wait; print "ended" }; Thread.pass; D.let_go; t.join')
  end

  # ferro-kdl's needed gems put every library but kdl's in the process.
  def test_the_extension_without_ferro_kdl_finds_no_kdl
    extension = File.join(TestSharing.dependent, "dependent")
    _, errors, status = load_in_child(*NEEDED_FEATURES, extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension records the library it imports by its file name,
  # which is ferro-kdl's.
  def test_the_extension_imports_the_library_ferro_kdl_carries
    extension = File.join(TestSharing.dependent, "dependent.#{RbConfig::CONFIG['DLEXT']}")

    assert_includes File.binread(extension), KdlSuite.dylib
  end

  def test_ferro_kdl_records_the_features_it_was_built_with
    assert_equal Kdl::FEATURES, LibraryFeatures.installed("ferro-kdl", ROOT).names
  end

  # A gem built with another of ferro-kdl's option sets, as after ferro-kdl
  # was installed again with another: requiring it gives both and says to
  # install the gem again, before the extension, whose symbols the library
  # may lack, loads.
  def test_requiring_a_gem_built_with_another_option_set_says_to_install_it_again
    ([[], %w[v1], %w[v1 v1-fallback]] - [Kdl::FEATURES]).each do |other|
      Dir.mktmpdir("ferro-kdl-stale") do |folder|
        FileUtils.cp(loader, folder)
        LibraryFeatures.new("ferro-kdl", other).write(folder)
        _, errors, status = load_in_child(loader(folder), script: "")

        refute_predicate status, :success?
        assert_includes errors, "ferro-kdl is installed with#{Kdl::FEATURES.empty? ? 'out features' : " #{Kdl::FEATURES.join(', ')}"}, " \
          "and ferro-kdl_dependent was built"
        assert_includes errors, "install ferro-kdl_dependent again, from source (LoadError)"
      end
    end
  end
end
