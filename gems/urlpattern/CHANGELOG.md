<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-urlpattern are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-urlpattern/vX.Y.Z`.

## [Unreleased]

### Added

- `Ferro::Urlpattern`, binding urlpattern 0.6.0: `UrlPattern.parse`, `#test`, `#exec`, and `#has_regexp_groups`; `UrlPatternInit` with `parse_constructor_string`; `UrlPatternOptions`; `RegexSyntax`; `UrlPatternMatchInput`; `UrlPatternResult` and `UrlPatternComponentResult`; `Component`, `Matcher`, and `InnerMatcher`; and the `Error` classes, one for each variant of the crate's `Error`. A URL is a `Ferro::Url::Url` from ferro-url, which the gem depends on.
- Any panic inside urlpattern raises `Ferro::Urlpattern::Error` instead of ending the process.

[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/urlpattern
