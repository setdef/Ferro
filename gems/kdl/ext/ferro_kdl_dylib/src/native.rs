// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The native objects behind Ruby's values.
//!
//! Each has a class of `Ferro::Kdl::Native`, whose type record this library
//! holds (`gems/kdl/docs/contributors/design.md`, "The crates"). A Ruby
//! `KdlDocument` holds a `Native::Document`, and so on, so another gem's
//! Rust reads one through `values.rs`.

use std::sync::OnceLock;

use ferro_kdl_core::format_config::Fields;
use ferro_kdl_core::place::{Held, Spot};
use kdl::{
    de, FormatConfig, FormatConfigBuilder, KdlDocument, KdlEntry, KdlError, KdlIdentifier, KdlNode,
};

use crate::place::Holder;

/// Fails to compile if one of kdl's types stops being `Send` and `Sync`,
/// which `frozen_shareable` and the extension's Ractor-safe mark rely on.
const fn assert_send_and_sync<T: Send + Sync>() {}

const _: () = assert_send_and_sync::<KdlDocument>();

const _: () = assert_send_and_sync::<KdlNode>();

const _: () = assert_send_and_sync::<KdlEntry>();

const _: () = assert_send_and_sync::<KdlIdentifier>();

const _: () = assert_send_and_sync::<KdlError>();

const _: () = assert_send_and_sync::<de::Error>();

const _: () = assert_send_and_sync::<FormatConfig<'static>>();

const _: () = assert_send_and_sync::<FormatConfigBuilder<'static>>();

/// A document: one that was parsed, or the children of a node, at its
/// place in the tree it came from (`place.rs`).
///
/// A change copies a tree that anything else holds before it changes it, and
/// kdl's document is `Send` and `Sync`, so a frozen one is shareable
/// (`gems/kdl/docs/contributors/design.md`, "Ractors"). The tree's `Arc`
/// lets work without the GVL keep the document it reads, whatever Ruby does
/// with the object meanwhile, and whichever of them drops it last takes it
/// apart without recursion (`Tree`).
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Document",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct NativeDocument(pub Held);

impl Holder for NativeDocument {
    const CLASS: &'static str = "Ferro::Kdl::Native::Document";

    fn held(&self) -> &Held {
        &self.0
    }

    fn holding(spot: Spot) -> Self {
        Self(Held::new(spot))
    }
}

/// A node at its place in a tree, as a `NativeDocument` is.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Node",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct NativeNode(pub Held);

impl Holder for NativeNode {
    const CLASS: &'static str = "Ferro::Kdl::Native::Node";

    fn held(&self) -> &Held {
        &self.0
    }

    fn holding(spot: Spot) -> Self {
        Self(Held::new(spot))
    }
}

/// An entry at its place in a tree, as a `NativeDocument` is: an entry of
/// the node at the spot, or the entry the tree holds.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Entry",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct NativeEntry(pub Held);

impl Holder for NativeEntry {
    const CLASS: &'static str = "Ferro::Kdl::Native::Entry";

    fn held(&self) -> &Held {
        &self.0
    }

    fn holding(spot: Spot) -> Self {
        Self(Held::new(spot))
    }
}

/// An identifier. Nothing changes one once it is made, and kdl's is `Send`
/// and `Sync`, so a frozen one is shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Identifier",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeIdentifier(pub KdlIdentifier);

/// A `FormatConfig`: kdl's value, owned. kdl's is `Send` and `Sync`, so a
/// frozen one is shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::FormatConfig",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeFormatConfig(pub Fields);

/// A `FormatConfigBuilder`: the fields its `FormatConfig` holds.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::FormatConfigBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeFormatConfigBuilder(pub Fields);

/// A `de::Error`, which a Ruby `De::Error` holds.
///
/// kdl gives no way to build one with a span or a label
/// (`src/de.rs:213-283`), so another gem's Rust could not have back every
/// field of an error Ruby holds unless Ruby held the crate's value. It is
/// empty only in an object Ruby allocated for a copy.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::DeError",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct NativeDeError(pub OnceLock<de::Error>);

/// `Ferro::Kdl::Native::Snapshot`: the place a native object held when
/// Ruby 4.1 copied it for another Ractor.
///
/// Nothing changes a tree that two places hold (`Held::change`), so it is
/// frozen and shareable, and Ruby hands it to the receiver as it is. It
/// names the class it was taken from, which the copy must have.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Snapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeSnapshot {
    /// The class's full name.
    pub class: &'static str,
    /// The place.
    pub spot: Spot,
}
