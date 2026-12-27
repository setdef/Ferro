// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Tests of what kdl itself does, which the Ruby tests of
//! `gems/kdl` rely on.

use std::sync::Arc;

use kdl::KdlDiagnostic;
use miette::{Severity, SourceSpan};

/// Rust prints miette's `SourceSpan` and `Severity` as the Ruby tests
/// pin them.
#[test]
fn a_diagnostic_prints_miettes_span_and_severity() {
    let diagnostic = KdlDiagnostic {
        input: Arc::new("y".to_owned()),
        span: SourceSpan::from(0..=0),
        message: None,
        label: Some("l".to_owned()),
        help: None,
        severity: Severity::Advice,
    };
    assert_eq!(
        format!("{diagnostic:?}"),
        "KdlDiagnostic { input: \"y\", span: SourceSpan { offset: SourceOffset(0), length: 1 }, message: None, label: Some(\"l\"), help: None, severity: Advice }"
    );
}
