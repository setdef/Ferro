// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Tests of what kdl itself does, which the Ruby tests of
//! `gems/kdl` rely on.

use kdl::{KdlIdentifier, NodeKey};

/// `NodeKey`'s derives: its variants compare by variant and field, and
/// the crate gives it `Debug` text the gem answers as it is.
#[test]
fn a_key_compares_by_variant_and_field() {
    let key = |text: &str| NodeKey::Key(KdlIdentifier::from(text));
    assert_eq!(key("a"), key("a"));
    assert_ne!(key("a"), key("b"));
    assert_ne!(key("a"), NodeKey::Index(0));
    assert_eq!(NodeKey::Index(2), NodeKey::Index(2));
    assert_ne!(NodeKey::Index(2), NodeKey::Index(3));
}

#[test]
fn debug_names_the_variant_and_its_field() {
    assert_eq!(format!("{:?}", NodeKey::Index(2)), "Index(2)");
    assert!(format!("{:?}", NodeKey::Key(KdlIdentifier::from("a")))
        .starts_with("Key(KdlIdentifier { value: \"a\", repr: None, span: "));
}
