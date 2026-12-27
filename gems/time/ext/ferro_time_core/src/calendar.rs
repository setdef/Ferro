// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `calendar` module does without calling Ruby.

use crate::Failure;

/// A dispatch name the native layer does not know: only a direct call
/// into `Native` can reach this.
#[must_use]
pub fn unknown(owner: &str, name: &str) -> Failure {
    Failure::Argument(format!("no {owner} method {name}"))
}
