# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require File.join(File.dirname(UsageSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")

# Another Ferro gem's extension, built in a workspace of its own against
# usage-lib's shared library with the features ferro-usage_lib records, and kept in a
# folder without it, loads once ferro-usage_lib is loaded and fails without it: the
# system's loader gives it the copy ferro-usage_lib put in the process, and it
# calls usage's code there. It takes each value ferro-usage_lib made as usage's, and
# ferro-usage_lib takes those it makes. Where ferro-usage_lib was built with other
# features than the extension, requiring it raises before the extension
# loads (gems/usage_lib/docs/contributors/design.md, "A gem that uses ferro-usage_lib").
# test/fixtures/dependent stands for that gem.
class TestSharing < Minitest::Test
  include UsageSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # The library crates a gem that uses ferro-usage_lib writes into its folder, as
  # its extconf.rb writes them, each from the gem that carries it: the
  # crate's folder there, and the folder it goes to. Every gem ferro-usage_lib
  # requires carries one, but ferro-std; ferro-magnus carries the patched
  # magnus too.
  LIBRARY_CRATES = NEEDED_FEATURES.drop(1).zip(LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(UsageSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_usage_lib_core") => "ext/ferro_usage_lib_core",
    File.join(ROOT, "ext", "ferro_usage_lib_dylib") => "ext/ferro_usage_lib_dylib"
  ).freeze

  # The folder of the fixture's gem, built once for the whole class, which is
  # removed when the tests end.
  def self.dependent
    @dependent ||= build_dependent(Dir.mktmpdir("ferro-usage_lib-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as such a gem's extconf.rb builds its extension: with ferro-std's
  # toolchain, with std as a shared library in every crate, the dylibs among
  # them, and with the features the installed ferro-usage_lib records, which it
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
    features = LibraryFeatures.installed("ferro-usage_lib", ROOT)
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
      FileUtils.cp(File.join(FIXTURE, "ferro_usage_lib_dependent.rb"), folder)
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
    options = features.names.flat_map { |feature| ["--features", feature] }
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *options, *target, "--", *toolchain.rustc_args]
  end

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, usage-lib, and the crates below them, which can take longer than the
  # test watchdog gives one test.
  dependent

  # Runs +script+ in a child Ruby that requires each of +features+ first,
  # and answers its standard output, standard error, and status.
  private def load_in_child(*features, script:)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    Open3.capture3(UNBUNDLED.merge("PATH" => UsageSuite.path_without_native), RbConfig.ruby, *INCLUDES, "-",
      stdin_data: "#{requires}\n#{script}")
  end

  # The file a gem that uses ferro-usage_lib is required by, in +folder+.
  private def loader(folder = TestSharing.dependent)
    File.join(folder, "ferro_usage_lib_dependent.rb")
  end

  # What +script+ prints in a child that loads the fixture's gem.
  private def printed(script)
    output, errors, status = load_in_child(loader, script: "U = Ferro::UsageLib\nD = FerroUsageLibDependent\n#{script}")

    assert_predicate status, :success?, errors
    output
  end

  # A spec with something for each type of usage's model.
  SPEC = <<~KDL
    bin "deploy"
    version "1.2.0"
    about "Deploy the app"
    example "deploy run 1.4.0" header="Run" help="Deploys" lang="sh"
    exit_code 3 "No server"
    flag "-v --verbose" help="Print each step" global=#true
    config {
      file "deploy.toml" findup=#true
      prop "jobs" type="Integer" default=4 env="JOBS" help="How many at once"
    }
    cmd "run" help="Deploy a version" {
      flag "--env <env>" default="staging" env="DEPLOY_ENV" {
        choices "staging" "production"
      }
      arg "<version>" help="The version"
    }
    complete "version" run="git tag"
  KDL

  # The Ruby that a child runs first, which holds a value of every class.
  VALUES = <<~RUBY
    spec = U::Spec.from_str(#{SPEC.dump})
    run = spec.cmd.subcommands.fetch("run")
    env = run.flags.first
    output = U::Parser.new(spec).with_env({}).parse(%w[deploy -v run 1.4.0])
    raised = lambda do |&call|
      call.call
      raise "nothing raised"
    rescue U::Error::UsageErr, U::Error::EnumParseError, U::Miette::Error => e
      e
    end
    config = U::Spec::Config
    type = U::Spec::ConfigType
    role = U::Parse::TokenRole
    origin = U::Parse::ValueOrigin
    err = U::Error::UsageErr
    span = U::Miette::SourceSpan.from(2...5)
    variants = ->(enum) { enum.constants.map { |name| enum.const_get(name) }.grep(enum) }
    values = {
      "Spec" => [spec, U::Spec.default],
      "SpecCommand" => [spec.cmd, run],
      "SpecFlag" => [env, U.spec_flag("-q", "--quiet", help: "h")],
      "SpecArg" => [run.args.first],
      "SpecChoices" => [env.arg.choices, U::SpecChoices.new(%w[a b])],
      "SpecClause" => [U::SpecClause.default],
      "SpecComplete" => [spec.complete.fetch("version")],
      "Spec::Cmd::SpecExample" => spec.examples,
      "Spec::Cmd::SpecHeading" => [U::Spec::Cmd::SpecHeading.new("t", "h")],
      "SpecExitCode" => spec.exit_codes,
      "SpecEnv" => [U::SpecEnv.new("A").help("h").hide(true)],
      "SpecGroup" => [U::SpecGroup.new("g", %w[a b])],
      "SpecMount" => [U::SpecMount.new("x --usage"), U::SpecMount.overriding_default("y")],
      "SpecOutput" => [U::SpecOutput.new("json").framing(U::Framing::Jsonl).help("h")],
      "SpecUnknownEnv" => [U::SpecUnknownEnv.new("P_").allow("P_A")],
      "SpecView" => [U::SpecView.default],
      "SpecFlagSet" => [U::SpecFlagSet.default],
      "Spec::Config::SpecConfig" => [spec.config],
      "Spec::Config::SpecConfigSource" => [config::SpecConfigSource.default],
      "Spec::Config::SpecConfigFile" => spec.config.files,
      "Spec::Config::SpecConfigProp" => [spec.config.props.fetch("jobs")],
      "Parse::TokenBinding" => output.tokens,
      "SpecFlagBuilder" => [U::SpecFlag.builder.name("n").long("n")],
      "SpecArgBuilder" => [U::SpecArg.builder.name("n")],
      "SpecCommandBuilder" => [U::SpecCommand.builder.name("n")],
      "SpecAdmonition" => [U::SpecAdmonition.note("n"), U::SpecAdmonition.warning("w")],
      "SpecAdmonitionKind" => variants.(U::SpecAdmonitionKind),
      "SpecChoice" => [U::SpecChoice.new("v", "h", true, [U::SpecChoiceAlias.new("a", false)])],
      "SpecChoiceAlias" => [U::SpecChoiceAlias.new("a", true)],
      "SpecCommandEffect" => variants.(U::SpecCommandEffect),
      "SpecDefaultIf" => [U::SpecDefaultIf.new("s", "w", "v"), U::SpecDefaultIf.new("s", nil, "v")],
      "SpecDoubleDashChoices" => variants.(U::SpecDoubleDashChoices),
      "SpecFlagAction" => variants.(U::SpecFlagAction),
      "SpecRequiredIfEq" => [U::SpecRequiredIfEq.new("s", "v")],
      "SpecRequiresIf" => [U::SpecRequiresIf.new("v", "r")],
      "Spec::DataTypes::SpecDataTypes" => variants.(U::Spec::DataTypes::SpecDataTypes),
      "Spec::Config::SpecConfigFileScope" => variants.(config::SpecConfigFileScope),
      "Spec::Config::SpecConfigMerge" => variants.(config::SpecConfigMerge),
      "Spec::Config::SpecConfigScope" => variants.(config::SpecConfigScope),
      "Spec::Config::SpecConfigValue" => [true, -7, 1.5, "s"].map { |value| config::SpecConfigValue.from(value) },
      "Spec::ConfigType::Base" => [type::Base::Path, type::Base.from("mine")],
      "Spec::ConfigType::SpecConfigType" => %w[string list<string> set<path> map<string,int> option<int> int|string]
        .map { |text| type::SpecConfigType.from_str(text) },
      "Framing" => variants.(U::Framing),
      "Selector" => [U::Selector::Value.new("--f", "v"), U::Selector::Present.new("--f")],
      "UnknownFlags" => variants.(U::UnknownFlags),
      "Parse::ParseValue" => [U::Parse::ParseValue::Bool.new(true), U::Parse::ParseValue::String.new("s"),
        U::Parse::ParseValue::MultiBool.new([true, false]), U::Parse::ParseValue::MultiString.new(%w[a b])],
      "Parse::ValueOrigin" => [origin::DefaultMissing, origin::Default, origin::Env.new("E"), origin::DefaultIf.new("s", "w")],
      "Parse::TokenRole" => [role::Program, role::Separator, role::Restart, role::External, role::Unread, role::Command.new("c"),
        role::Flag.new(env, "--env", false), role::Value.new(env, %w[a], true), role::Arg.new(run.args.first, %w[a]),
        role::Builtin.new("-h"), role::ValueTerminator.new("e"), role::UnknownFlag.new(nil), role::Refused.new("r"),
        role::Sigil.new(run.args.first, "+", %w[a]), role::ClauseSeparator.new("n")],
      "Warning" => [U::Warning.flag("f", "m", "1", "2"), U::Warning.env("E", "F")],
      "WarningKind" => variants.(U::WarningKind),
      "Miette::SourceSpan" => [span],
      "Miette::SourceOffset" => [U::Miette::SourceOffset.from(7)],
      "Miette::NamedSource" => [U::Miette::NamedSource.new("n", "é")],
      "Complete::CompleteOptions" => [U::Complete::CompleteOptions.new("usage", "zsh", "b", "k", spec, nil, "f")],
      "Sdk::SdkLanguage" => variants.(U::Sdk::SdkLanguage),
      "Sdk::SdkOptions" => [U::Sdk::SdkOptions.new(U::Sdk::SdkLanguage::Python, "p", nil)],
      "Sdk::SdkFile" => [U::Sdk::SdkFile.new("a/b.py", "c")],
      "Sdk::SdkOutput" => [U::Sdk::SdkOutput.new([U::Sdk::SdkFile.new("a", "b")])],
      "Go::GoOptions" => [U::Go::GoOptions.new("p"), U::Go::GoOptions.default],
      "Go::ValueType" => variants.(U::Go::ValueType),
      "Error::UsageErr" => [
        err::InvalidFlag.new(token: "-x", reason: "r", span:, input: "a -x"), err::MissingArg.new("a"),
        err::InvalidInput.new("m", span, U::Miette::NamedSource.new("n", "source")),
        err::VarArgTooFew.new(name: "n", min: 2, got: 1), err::UnknownEnv.new(prefix: "P_", names: %w[P_A]),
        err::FromUtf8Error.new("\\xFF".b), err::IO.new(IOError.new("gone")), err::Miette.new(U::Miette::MietteError.new("m")),
        raised.call { U::Spec.from_str("flag {") },
      ],
      "Error::EnumParseError" => [raised.call { U::Framing.from_str("nope") }],
      "Miette::MietteError" => [U::Miette::MietteError.new("m")],
      "Miette::Error" => [raised.call { U::Parser.new(spec).parse(%w[deploy run]) }, U::Miette::Error.msg("plain"),
        U::Miette::Error.new(ArgumentError.new("mine"))],
    }
    if U::FEATURES.include?("cli-help")
      values["Docs::Cli::Style"] = [U::Docs::Cli::Style::PLAIN, U::Docs::Cli::Style::COLOURED]
    end
    if U::FEATURES.include?("markdown")
      markdown = U::Docs::Markdown
      values["Docs::Markdown::MarkdownTemplate"] = variants.(markdown::MarkdownTemplate)
      values["Docs::Markdown::MarkdownTheme"] = variants.(markdown::MarkdownTheme)
      values["Docs::Markdown::MarkdownRenderer"] = [markdown::MarkdownRenderer.new(spec).with_header_level(2)]
    end
    values["Docs::Manpage::ManpageRenderer"] = [U::Docs::Manpage::ManpageRenderer.new(spec).with_section(5)] if U::FEATURES.include?("manpage")
  RUBY

  def test_the_extension_calls_usage_s_code_on_a_spec_ferro_usage_lib_made
    assert_equal "verbose", printed(%(print D.flags(U::Spec.from_str(#{SPEC.dump})).join(" ")))
  end

  # Each value, by its class, taken by the extension as usage's value and made
  # again: of the same class, and with the same Debug text, which prints every
  # field. usage's CompleteOptions and Parser have no Debug, and Parser's
  # options have a test of their own.
  def test_every_value_crosses_and_comes_back_with_every_field
    different = printed(<<~RUBY)
      #{VALUES}
      values.each do |name, each|
        raise "no value of \#{name}" if each.empty?
        each.each do |value|
          back = D.pass(name, value)
          told = ->(each) { each.respond_to?(:debug) ? each.debug : each.to_h.merge(spec: each.spec.debug) }
          same = [back.class, told.(back)] == [value.class, told.(value)]
          same &&= back.message == value.message if value.is_a?(Exception)
          puts "\#{name}: \#{value.debug} came back as \#{back.class} \#{back.debug}" unless same
        end
      end
      print "done"
    RUBY

    assert_equal "done", different
  end

  # A config choice, which no constructor makes. The other such type, a
  # flagset's use, never reaches Ruby: usage takes each out as it reads a spec.
  def test_a_value_only_a_spec_holds_crosses
    crossed = printed(<<~RUBY)
      spec = U::Spec.from_str(%(config { prop "level" { choices { choice "low" help="Little" } } }))
      choice = spec.config.props.values.first.choices.first
      print D.pass("Spec::Config::SpecConfigChoice", choice).debug == choice.debug
    RUBY

    assert_equal "true", crossed
  end

  # What crosses is the caller's own, which a reader's frozen copy isn't.
  def test_a_value_that_comes_back_is_the_caller_s
    changed = printed(<<~RUBY)
      spec = D.pass("Spec", U::Spec.from_str(#{SPEC.dump}).freeze)
      spec.bin = "other"
      print spec.bin
    RUBY

    assert_equal "other", changed
  end

  # A parser crosses with its options: with none of the mount's output given,
  # it says so rather than running the mount's command.
  def test_a_parser_crosses_with_its_options
    parsed = printed(<<~'RUBY')
      spec = U::Spec.from_str(%(bin "d"\nflag "--env <env>" env="E" global=#true\ncmd "p" { mount run="nobody-has-this --usage" }))
      parser = U::Parser.new(spec).with_env({ "E" => "moon" }).with_mount_outputs({ "nobody-has-this --usage" => %(cmd "n") })
      output = D.parse(D.pass("Parse::Parser", parser.without_running_commands), %w[d p n])
      print [output.class, D.command(output), output.flags.values.map(&:to_s)].inspect
    RUBY

    assert_equal '[Ferro::UsageLib::Parse::ParseOutput, "n", ["moon"]]', parsed
  end

  def test_a_parser_or_a_builder_that_was_used_up_raises_io_error
    messages = printed(<<~RUBY)
      parser = U::Parser.new(U::Spec.default)
      parser.parse(%w[x])
      builder = U::SpecArg.builder.name("n")
      builder.build
      [["Parse::Parser", parser], ["SpecArgBuilder", builder]].each do |name, value|
        D.pass(name, value)
      rescue IOError => e
        puts e.message
      end
    RUBY

    assert_equal "Ferro::UsageLib::Parse::Parser consumed by Parser#parse\nFerro::UsageLib::SpecArgBuilder consumed by build\n", messages
  end

  # usage tells a parse's flags apart by their Arc, so a flag that a parse
  # ferro-usage_lib made hands out is that very flag to the extension.
  def test_a_flag_of_a_parse_keeps_its_identity
    same = printed(<<~RUBY)
      spec = U::Spec.from_str(#{SPEC.dump})
      output = U::Parser.new(spec).with_env({}).parse(%w[deploy -v run 1])
      flag = output.flags.keys.first
      print D.same_flag(output, flag), " ", D.same_flag(output, D.pass("SpecFlag", flag))
    RUBY

    assert_equal "true false", same
  end

  def test_a_value_of_another_class_raises_type_error
    wrapped = %w[Spec SpecFlag SpecCommand]
    written = %w[SpecChoice Framing Parse::ParseValue Parse::Parser Miette::SourceSpan Error::UsageErr Miette::Error]
    messages = printed(<<~RUBY)
      #{(wrapped + written).inspect}.each do |name|
        D.pass(name, 7)
      rescue TypeError => e
        puts e.message
      end
    RUBY

    assert_equal wrapped.map { |name| "no implicit conversion of Integer into Ferro::UsageLib::#{name}" } +
      written.map { |name| "wrong argument type Integer (expected Ferro::UsageLib::#{name})" }, messages.lines(chomp: true)
  end

  # An error usage returns to the extension reaches Ruby as the exception
  # ferro-usage_lib raises for the same input.
  def test_usage_s_errors_are_the_exceptions_ferro_usage_lib_raises
    same = printed(<<~RUBY)
      caught = lambda do |&call|
        call.call
      rescue U::Error::UsageErr, U::Miette::Error => e
        [e.class, e.message, e.debug]
      end
      ["flag {", %(flg "-v")].each { |text| print caught.call { D.spec(text) } == caught.call { U::Spec.from_str(text) }, " " }
      spec = U::Spec.from_str(%(arg "<a>"))
      print caught.call { D.parse(U::Parser.new(spec), %w[x]) } == caught.call { U::Parser.new(spec).parse(%w[x]) }
    RUBY

    assert_equal "true true true", same
  end

  # Only usage makes a KdlError's value, and tera a TeraError's, so the
  # exception keeps it, and it comes back whole.
  def test_an_error_only_usage_makes_comes_back_whole
    crossed = printed(<<~RUBY)
      told = ->(error) { error.related.to_a.map { |each| each.merge(labels: each[:labels].to_a) } }
      errors = [begin; U::Spec.from_str("flag {"); rescue U::Error::UsageErr => e; e; end]
      if U::FEATURES.include?("markdown")
        markdown = U::Docs::Markdown
        renderer = markdown::MarkdownRenderer.new(U::Spec.default).with_template(markdown::MarkdownTemplate::Spec, "{{ nothing.here }}")
        errors << begin; renderer.render_spec; rescue U::Error::UsageErr => e; e; end
      end
      print errors.all? { |error|
        back = D.pass("Arc<Error::UsageErr>", error)
        [back, error].map { |each| [each.class, each.message, each.debug, told.(each)] }.uniq.one?
      }
    RUBY

    assert_equal "true", crossed
  end

  # A Marshal copy of such an exception keeps what Ruby reads of it, and no
  # value of usage's, so it can't cross.
  def test_a_marshal_copy_of_such_an_error_raises_type_error
    crossed = printed(<<~RUBY)
      begin
        U::Spec.from_str("flag {")
      rescue U::Error::UsageErr => e
        copy = Marshal.load(Marshal.dump(e))
        told = [e, copy].map { |each| each.related.map { |item| item[:message] } }
        print [copy.message == e.message, told.first == told.last && told.first.any?, (D.pass("Error::UsageErr", copy) rescue $!.class)].inspect
      end
    RUBY

    assert_equal "[true, true, TypeError]", crossed
  end

  # The extension's usage-lib is the one ferro-usage_lib was installed with, so
  # its parse checks a validate= expression only where ferro-usage_lib's does.
  def test_the_extension_runs_with_ferro_usage_lib_s_option_set
    script = <<~RUBY
      spec = U::Spec.from_str(%(arg "<a>" validate="value == 'yes'"))
      print((D.parse(U::Parser.new(spec), %w[x yes]).args.values.map(&:to_s) rescue $!.class))
    RUBY

    assert_equal U::FEATURES.include?("validation") ? '["yes"]' : "Ferro::UsageLib::Miette::Error", printed(script)
  end

  # A Ruby thread's stack holds about 80 levels of a read of a spec
  # (ferro_usage_lib_core's stack.rs).
  def test_the_extension_reads_a_spec_deeper_than_a_ruby_thread_s_stack
    script = <<~RUBY
      spec = D.spec(%(cmd "c" {) * 400 + "}" * 400)
      print D.text(spec) == spec.to_s
    RUBY

    assert_equal "true", printed(script)
  end

  def test_a_panic_in_the_extension_s_call_raises_the_gem_s_error
    assert_equal "Ferro::UsageLib::Error: usage panicked: boom",
      printed('begin; D.panicking; rescue StandardError => e; print [e.class, e.message].join(": "); end')
  end

  # The call ends only once another Ruby thread has run, so it hangs, and
  # the test watchdog ends the test, if the call holds the GVL.
  def test_other_threads_run_while_the_extension_s_call_does
    assert_equal "ended", printed('t = Thread.new { D.wait; print "ended" }; Thread.pass; D.let_go; t.join')
  end

  # ferro-usage_lib's needed gems put every library but usage-lib's in the process.
  def test_the_extension_without_ferro_usage_lib_finds_no_usage_lib
    extension = File.join(TestSharing.dependent, "dependent")
    _, errors, status = load_in_child(*NEEDED_FEATURES, extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension records the library it imports by its file name,
  # which is ferro-usage_lib's.
  def test_the_extension_imports_the_library_ferro_usage_lib_carries
    extension = File.join(TestSharing.dependent, "dependent.#{RbConfig::CONFIG['DLEXT']}")

    assert_includes File.binread(extension), UsageSuite.dylib
  end

  def test_ferro_usage_lib_records_the_features_it_was_built_with
    assert_equal U::FEATURES, LibraryFeatures.installed("ferro-usage_lib", ROOT).names
  end

  # A gem built with another of ferro-usage_lib's option sets, as after ferro-usage_lib
  # was installed again with another: requiring it gives both and says to
  # install the gem again, before the extension, whose symbols the library
  # may lack, loads.
  def test_requiring_a_gem_built_with_another_option_set_says_to_install_it_again
    ([[], %w[cli-help], %w[docs markdown manpage roff cli-help validation]] - [U::FEATURES]).each do |other|
      Dir.mktmpdir("ferro-usage_lib-stale") do |folder|
        FileUtils.cp(loader, folder)
        LibraryFeatures.new("ferro-usage_lib", other).write(folder)
        _, errors, status = load_in_child(loader(folder), script: "")

        refute_predicate status, :success?
        assert_includes errors, "ferro-usage_lib is installed with#{U::FEATURES.empty? ? 'out features' : " #{U::FEATURES.join(', ')}"}, " \
          "and ferro-usage_lib_dependent was built"
        assert_includes errors, "install ferro-usage_lib_dependent again, from source (LoadError)"
      end
    end
  end
end
