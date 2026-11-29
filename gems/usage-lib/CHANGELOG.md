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
- `Miette::Error` (also `Miette::Report`) with `downcast_ref`, `Miette::MietteError`, `Miette::SourceSpan`, `Miette::SourceOffset`, and `Miette::NamedSource`.

[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/usage-lib
