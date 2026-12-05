# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require_relative "test_helper"
require "tmpdir"

# A class method that makes a value answers an instance of its receiver, named
# or anonymous, as Class#new does
# (docs/contributors/design/translation.md, the rows for a class method on a
# subclass). The value is the caller's own, as the same call on the parent's
# answers.
class TestSubclassValues < Minitest::Test
  include UsageSuite

  TEXT = %(name "x"\nbin "x"\nflag "--verbose"\narg "<file>"\n)
  SCRIPT = %(#!/usr/bin/env -S usage bash\n#USAGE name "x"\n#USAGE bin "x"\n)

  DIR = Dir.mktmpdir("usage-lib-subclass")
  SPEC_FILE = File.join(DIR, "x.kdl").tap { |path| File.write(path, TEXT) }
  SCRIPT_FILE = File.join(DIR, "x.sh").tap { |path| File.write(path, SCRIPT) }
  Minitest.after_run { FileUtils.remove_entry(DIR) }

  # Each class with a class method that makes a value, and what the call is given.
  CALLS = [
    [U::Spec, :default, []],
    [U::Spec, :from_str, [TEXT]],
    [U::Spec, :from, [U::Spec.from_str(TEXT).cmd]],
    [U::Spec, :parse_file, [SPEC_FILE]],
    [U::Spec, :parse_script, [SCRIPT_FILE]],
    [U::Spec, :parse_script_str, [SCRIPT]],
    [U::Spec, :parse_str_with_path, [TEXT, SPEC_FILE]],
    [U::Spec, :parse_str_with_path_and_env, [TEXT, SPEC_FILE, {}]],
    [U::SpecArg, :default, []],
    [U::SpecArg, :from, ["<file>"]],
    [U::SpecArg, :from_str, ["<file>"]],
    [U::SpecFlag, :default, []],
    [U::SpecFlag, :from_str, ["--force"]],
    [U::SpecCommand, :default, []],
    [U::SpecChoices, :default, []],
    [U::SpecChoices, :new, [%w[a b]]],
    [U::SpecClause, :default, []],
    [U::SpecComplete, :default, []],
    [U::SpecComplete, :new, ["f"]],
    [U::Spec::Cmd::SpecExample, :default, []],
    [U::Spec::Cmd::SpecExample, :new, ["code"]],
    [U::Spec::Cmd::SpecHeading, :default, []],
    [U::Spec::Cmd::SpecHeading, :new, %w[title help]],
    [U::SpecExitCode, :default, []],
    [U::SpecExitCode, :new, [1, "help"]],
    [U::SpecEnv, :default, []],
    [U::SpecEnv, :new, ["NAME"]],
    [U::SpecGroup, :default, []],
    [U::SpecGroup, :new, ["group", %w[--a --b]]],
    [U::SpecMount, :default, []],
    [U::SpecMount, :new, ["run"]],
    [U::SpecMount, :overriding_default, ["run"]],
    [U::SpecOutput, :default, []],
    [U::SpecOutput, :new, ["json"]],
    [U::SpecUnknownEnv, :default, []],
    [U::SpecUnknownEnv, :new, ["P_"]],
    [U::SpecView, :default, []],
    [U::SpecFlagSet, :default, []],
    [U::Spec::Config::SpecConfig, :default, []],
    [U::Spec::Config::SpecConfig, :new, [{}]],
    [U::Spec::Config::SpecConfigProp, :default, []],
    [U::Spec::Config::SpecConfigProp, :new, []],
    [U::Spec::Config::SpecConfigSource, :default, []],
    [U::Spec::Config::SpecConfigFile, :default, []],
  ].freeze

  CALLS.each do |klass, meth, args|
    label = "#{klass.name.delete_prefix('Ferro::UsageLib::').gsub('::', '_').downcase}_#{meth}"

    define_method(:"test_#{label}_answers_an_instance_of_its_receiver") do
      parent = klass.public_send(meth, *args)
      subclasses_of(klass).each do |sub|
        made = sub.public_send(meth, *args)
        assert_instance_of sub, made
        refute_predicate made, :frozen?
        assert_equal parent.debug, made.debug if parent.respond_to?(:debug)
        assert_equal parent.to_s, made.to_s if parent.respond_to?(:to_s) && klass == U::Spec
      end
    end
  end
end
