// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The Ruby objects that hold a compiled `UrlPattern`.

use std::cell::Cell;

use ferro_magnus_dylib::magnus;
use ferro_regex_dylib::regex;
use magnus::{DataTypeFunctions, TypedData};
use regex::Regex;
use urlpattern::component::Component;
use urlpattern::matcher::{InnerMatcher, Matcher};
use urlpattern::regexp::RegExp;
use urlpattern::UrlPattern;

use crate::caller::Held;
use crate::ecma::Ecma;

/// The eight components of `pattern`, in the order of the crate's fields.
#[must_use]
pub const fn components<R: RegExp>(pattern: &UrlPattern<R>) -> [&Component<R>; 8] {
    [
        &pattern.protocol,
        &pattern.username,
        &pattern.password,
        &pattern.hostname,
        &pattern.port,
        &pattern.pathname,
        &pattern.search,
        &pattern.hash,
    ]
}

/// The caller's regular expression of `matcher`, if its inner matcher holds
/// one.
#[must_use]
pub fn matcher_held(matcher: &Matcher<Held>) -> Option<&Held> {
    match &matcher.inner {
        InnerMatcher::RegExp { regexp } => regexp.as_ref().ok(),
        InnerMatcher::Literal { .. } | InnerMatcher::SingleCapture { .. } => None,
    }
}

/// The caller's regular expressions of `pattern`: each component's, and its
/// matcher's.
#[must_use]
pub fn held_in(pattern: &UrlPattern<Held>) -> Vec<&Held> {
    components(pattern)
        .into_iter()
        .flat_map(|component| {
            [
                component.regexp.as_ref().ok(),
                matcher_held(&component.matcher),
            ]
        })
        .flatten()
        .collect()
}

/// A pattern compiled with `regex::Regex` or with `Ecma`.
pub enum Shared {
    Regex(UrlPattern<Regex>),
    EcmaRegexp(UrlPattern<Ecma>),
}

/// A pattern compiled with `regex::Regex` or with `Ecma`.
///
/// A Ruby `UrlPattern` holds it so that a match compiles nothing the crate
/// would not. It holds no Ruby object, so the collector has nothing to find in it, and
/// no method changes it, so a frozen one is shared between Ractors as it
/// stands, as the translation table's Ractor row has it for a value that is
/// `Send` and `Sync` and not `Clone` (`UrlPattern` derives only `Debug`,
/// urlpattern 0.6.0 `src/lib.rs:289`).
#[magnus::wrap(
    class = "Ferro::Urlpattern::Native::Pattern",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativePattern {
    pub compiled: Shared,
}

/// Fails the build for a type that is not `Send` and `Sync`.
pub const fn assert_send_sync<T: Send + Sync>() {}

// A release of urlpattern or regex that took `Send` or `Sync` from what a
// shareable value holds fails here, where a Ractor would otherwise share a
// value that is unsound to share.
const _: () = assert_send_sync::<NativePattern>();
const _: () = assert_send_sync::<Ecma>();

/// A pattern compiled with a caller's class, which holds the caller's
/// objects, and the number of crate calls running on it.
#[derive(TypedData)]
#[magnus(
    class = "Ferro::Urlpattern::Native::CallerPattern",
    free_immediately,
    size,
    mark
)]
pub struct CallerPattern {
    pub pattern: UrlPattern<Held>,
    pub active: Cell<usize>,
}

/// The collector finds the caller's objects through the pattern.
impl DataTypeFunctions for CallerPattern {
    fn mark(&self, marker: &magnus::gc::Marker) {
        for held in held_in(&self.pattern) {
            held.mark(marker);
        }
    }
}
