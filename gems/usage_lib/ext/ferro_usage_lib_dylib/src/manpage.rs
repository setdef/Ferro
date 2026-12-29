// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's man page renderer, as a Ruby object holds it (usage-lib 7.6.0
//! `src/docs/manpage/renderer.rs`).

use ferro_usage_lib_core::renderer::Rendering;
use usage::docs::manpage::ManpageRenderer;

/// `Ferro::UsageLib::Docs::Manpage::ManpageRenderer`, holding usage's
/// renderer; shareable when frozen, as `RMarkdown` is.
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::Docs::Manpage::ManpageRenderer",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RManpage(pub Rendering<ManpageRenderer>);
