<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Binds usage-lib 7.4.1.
- `Spec.from_str`, `parse_file`, `parse_script`, `parse_script_str`, `parse_str_with_path`, and `parse_str_with_path_and_env`; `Spec#to_s`, writing the spec as KDL, and `#debug`; `Spec.is_true` and `is_false`.
- `Error::UsageErr`, with a subclass per variant and its fields; `Error::EnumParseError`; and `Error`, raised for a panic inside usage.
- The spec model, frozen and with a reader for each public field: `Spec`'s readers, `is_empty`, `completer`, `for_view`, and `view_for_program`; `SpecCommand` with `find_subcommand`, `all_subcommands`, `effect_of`, and `max_effect`; `SpecFlag` and `SpecArg` with `from_str`, `env_names`, and comparison by name, and `SpecArg.from`; `SpecChoices` with `values`, `matches`, `values_from_run`, and `resolved_values`; `SpecClause`, `SpecComplete`, `Spec::Cmd::SpecExample`, `Spec::Cmd::SpecHeading`, `SpecExitCode`, `SpecGroup`, `SpecMount`, `SpecOutput` with `select_argv`, `SpecUnknownEnv` with `unknown`, `SpecView`, `SpecFlagSet`, and `Spec::Flagset::SpecUse`.
- `SpecAdmonition`, `SpecRequiredIfEq`, `SpecRequiresIf`, `SpecDefaultIf`, `SpecChoice`, `SpecChoiceAlias`, and `Selector::Value` and `Selector::Present` as `Data` values.
- `SpecAdmonitionKind`, `SpecDoubleDashChoices`, `SpecFlagAction`, `SpecCommandEffect`, `Framing`, `UnknownFlags`, and `Spec::DataTypes::SpecDataTypes` as frozen constants.
- `effective_exit_codes`, `effective_outputs`, `effective_select`, `Spec::Output.has_outputs`, and `Spec::UnknownEnv.declared_env_names`, and each `usage::spec` module's path to the classes above.
- `Miette::Error` (also `Miette::Report`) with `downcast_ref`, `Miette::MietteError`, `Miette::SourceSpan`, `Miette::SourceOffset`, and `Miette::NamedSource`.

[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/usage-lib
