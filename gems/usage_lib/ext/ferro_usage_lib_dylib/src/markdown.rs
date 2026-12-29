// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's Markdown renderer, as a Ruby object holds it, and its two
//! fieldless enums (usage-lib 7.6.0 `src/docs/markdown/renderer.rs`).

use ferro_usage_lib_core::renderer::Rendering;
use magnus::{prelude::*, Error, Ruby, Value};
use usage::docs::markdown::{MarkdownRenderer, MarkdownTemplate, MarkdownTheme};

use crate::from_ruby::{instance, FromRuby};
use crate::options::{constants, Constant};
use crate::to_ruby::{at, ToRuby};

/// `Ferro::UsageLib::Docs::Markdown::MarkdownRenderer`, holding usage's
/// renderer.
///
/// A frozen one is shareable: the renderer is `Sync`, and only
/// its `with_` methods, which Ruby refuses on a frozen object, change it.
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::Docs::Markdown::MarkdownRenderer",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RMarkdown(pub Rendering<MarkdownRenderer>);

impl RMarkdown {
    /// Replaces the renderer with what `change` answers for a copy of it.
    pub fn change(&self, change: impl FnOnce(MarkdownRenderer) -> MarkdownRenderer) {
        let mut renderer = self.0.lock();
        let changed = change(renderer.clone());
        *renderer = changed;
    }
}

constants! {
    MarkdownTemplate => "Docs::Markdown::MarkdownTemplate" [Spec, Index, Command, Argument, Flag, Config],
    MarkdownTheme => "Docs::Markdown::MarkdownTheme" [Compact, Detailed],
}
