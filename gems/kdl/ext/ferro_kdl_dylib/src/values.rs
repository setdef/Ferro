// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The conversions, both ways, between kdl's values and the Ruby objects
//! that stand for them (`gems/kdl/docs/contributors/design.md`, "Values in
//! another gem").
//!
//! Each class is one ferro-kdl writes in Ruby, so magnus knows no type
//! record for it. A document, a node, an entry, an identifier, a formatting
//! configuration, and a `De::Error` each hold a native object, whose record
//! this library has (`native.rs`), and the rest cross field by field, as
//! ferro-kdl's extension sends and reads them (`parts.rs`). So another gem's
//! author writes no conversion.

use std::fmt::Display;

use ferro_kdl_core::format_config::Fields;
use ferro_kdl_core::stack::{self, Root, Tree};
use kdl::{
    de, se, KdlDiagnostic, KdlDocument, KdlDocumentFormat, KdlEntry, KdlEntryFormat, KdlError,
    KdlIdentifier, KdlNode, KdlNodeFormat, KdlValue, NodeKey,
};
use magnus::{
    prelude::*, typed_data::Obj, Error, Exception, Module, RArray, RClass, RModule, Ruby,
    TryConvert, Value,
};

use crate::gvl::released;
use crate::native::{
    NativeDeError, NativeDocument, NativeEntry, NativeFormatConfig, NativeFormatConfigBuilder,
    NativeIdentifier, NativeNode,
};
use crate::parts;
use crate::place::{HeldExt, Holder, Spot};
use crate::raise::{gem, lost, Raise};

/// A type of kdl's that a Ruby object of ferro-kdl's stands for.
pub trait RubyValue: Sized {
    /// The crate's value that `value` stands for, with every field `value`
    /// has. An instance of a subclass stands for what its class does.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, worded as Ruby words a
    /// wrong argument's.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`, with every field `self` has,
    /// as the caller's own: unfrozen, unless its class freezes each instance.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// Raises `TypeError` unless `value` is an instance of `class`.
fn check(ruby: &Ruby, value: Value, class: impl Module + Display) -> Result<(), Error> {
    if value.is_kind_of(class) {
        return Ok(());
    }
    let given: Value = value.funcall("class", ())?;
    Err(Error::new(
        ruby.exception_type_error(),
        format!("wrong argument type {given} (expected {class})"),
    ))
}

/// The class `name` of `Ferro::Kdl`.
fn class(ruby: &Ruby, name: &str) -> Result<RClass, Error> {
    gem(ruby)?.const_get(name)
}

/// The module `name` of `Ferro::Kdl`, a private one among them.
fn module(ruby: &Ruby, name: &str) -> Result<RModule, Error> {
    gem(ruby)?.const_get(name)
}

/// The native object that `value`, an instance of the class `name`, holds.
fn native<T: TryConvert>(value: Value, name: &str) -> Result<T, Error> {
    let ruby = Ruby::get_with(value);
    check(&ruby, value, class(&ruby, name)?)?;
    value.funcall("native", ())
}

/// A type of kdl's whose Ruby object holds a place in a tree: a document, a
/// node, or an entry.
pub trait Placed: Clone + Send + Sized {
    /// The native object behind Ruby's.
    type Native: Holder;

    /// The name of Ruby's class in `Ferro::Kdl`.
    const CLASS: &'static str;

    /// The value at `spot`.
    fn at(spot: &Spot) -> Option<&Self>;

    /// `self` as the top of a tree.
    fn root(self) -> Root;
}

impl Placed for KdlDocument {
    type Native = NativeDocument;

    const CLASS: &'static str = "KdlDocument";

    fn at(spot: &Spot) -> Option<&Self> {
        spot.document()
    }

    fn root(self) -> Root {
        Root::Document(self)
    }
}

impl Placed for KdlNode {
    type Native = NativeNode;

    const CLASS: &'static str = "KdlNode";

    fn at(spot: &Spot) -> Option<&Self> {
        spot.node()
    }

    fn root(self) -> Root {
        Root::Node(self)
    }
}

impl Placed for KdlEntry {
    type Native = NativeEntry;

    const CLASS: &'static str = "KdlEntry";

    fn at(spot: &Spot) -> Option<&Self> {
        spot.entry()
    }

    fn root(self) -> Root {
        Root::Entry(self)
    }
}

/// The place that `value`, an instance of `T`'s Ruby class, holds.
fn spot<T: Placed>(ruby: &Ruby, value: Value) -> Result<Spot, Error> {
    native::<Obj<T::Native>>(value, T::CLASS)?.held().spot(ruby)
}

/// Runs `work` on the kdl value `value` holds, where it is, with the GVL
/// released, on a large stack when its tree is deep.
///
/// It copies nothing, and no change that Ruby makes meanwhile reaches what
/// `work` reads (`gems/kdl/docs/contributors/design.md`, "Changes").
///
/// # Errors
///
/// `TypeError` for an object of another class, `Ferro::Kdl::Error` for a
/// panic in `work`, or the exception of an interrupt that raised, which takes
/// effect once `work` ends.
pub fn read<T: Placed, R: Send>(
    ruby: &Ruby,
    value: Value,
    work: impl FnOnce(&T) -> R + Send,
) -> Result<R, Error> {
    let spot = spot::<T>(ruby, value)?;
    let depth = spot.depth();
    released(ruby, || stack::over(depth, || T::at(&spot).map(work)))?
        .and_then(|outcome| outcome)
        .map_err(|panic| panic.into_error(ruby))?
        .ok_or_else(|| lost(ruby))
}

/// A document, a node, or an entry, as a copy, made on a large stack when its
/// tree is deep, since kdl's `Clone` recurses.
///
/// kdl's `Drop` recurses too, and a Ruby thread's stack holds few levels, so
/// a caller that needs only to read uses `read`, and one that keeps a deep
/// value lets it drop in a `Tree`
/// (`gems/kdl/docs/contributors/design.md`, "Values in another gem").
impl<T: Placed> RubyValue for T {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let spot = spot::<T>(&ruby, value)?;
        stack::over(spot.depth(), || T::at(&spot).cloned())
            .map_err(|panic| panic.into_error(&ruby))?
            .ok_or_else(|| lost(&ruby))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let native = T::Native::holding(Spot::top(Tree::new(self.root())));
        class(ruby, T::CLASS)?.funcall("wrap", (ruby.obj_wrap(native),))
    }
}

impl RubyValue for KdlIdentifier {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        native::<Obj<NativeIdentifier>>(value, "KdlIdentifier").map(|native| native.0.clone())
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        class(ruby, "KdlIdentifier")?.funcall("wrap", (ruby.obj_wrap(NativeIdentifier(self)),))
    }
}

/// `KdlValue`, whose variants' classes include the module `KdlValue`.
impl RubyValue for KdlValue {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, module(&ruby, "KdlValue")?)?;
        parts::value_of(value.funcall("parts", ())?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        module(ruby, "Snapshot")?.funcall("value", (parts::value(ruby, &self),))
    }
}

/// `NodeKey`, whose variants' classes include the module `NodeKey`.
impl RubyValue for NodeKey {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, module(&ruby, "NodeKey")?)?;
        parts::key_of(value.funcall("parts", ())?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let (variant, field) = match self {
            Self::Key(identifier) => ("Key", identifier.into_ruby(ruby)?),
            Self::Index(index) => ("Index", ruby.into_value(index)),
        };
        module(ruby, "NodeKey")?
            .const_get::<_, RClass>(variant)?
            .funcall("new", (field,))
    }
}

/// The fields of `value`, an instance of the `Data` class `name`, in the
/// order the crate declares them.
fn members(value: Value, name: &str) -> Result<RArray, Error> {
    let ruby = Ruby::get_with(value);
    check(&ruby, value, class(&ruby, name)?)?;
    value.funcall("deconstruct", ())
}

impl RubyValue for KdlDocumentFormat {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let fields = members(value, "KdlDocumentFormat")?;
        Ok(Self {
            leading: fields.entry(0)?,
            trailing: fields.entry(1)?,
        })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        module(ruby, "Snapshot")?.funcall("document_format", (parts::document_format(&self),))
    }
}

impl RubyValue for KdlNodeFormat {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let texts = Vec::try_convert(members(value, "KdlNodeFormat")?.as_value())?;
        parts::node_format_of(&Ruby::get_with(value), texts)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        module(ruby, "Snapshot")?.funcall("node_format", (parts::node_format(&self),))
    }
}

impl RubyValue for KdlEntryFormat {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let texts = members(value, "KdlEntryFormat")?;
        let keep: bool = texts.pop()?;
        parts::entry_format_of(
            &Ruby::get_with(value),
            Vec::try_convert(texts.as_value())?,
            keep,
        )
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        module(ruby, "Snapshot")?.funcall("entry_format", (parts::entry_format(&self),))
    }
}

/// A `FormatConfig`'s fields, owned, since kdl's borrows its `indent`:
/// `Fields::config` answers kdl's.
impl RubyValue for Fields {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        native::<Obj<NativeFormatConfig>>(value, "FormatConfig").map(|native| native.0.clone())
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        class(ruby, "FormatConfig")?.funcall("wrap", (ruby.obj_wrap(NativeFormatConfig(self)),))
    }
}

/// A `FormatConfigBuilder`, by the fields it holds, since kdl's borrows its
/// `indent` too: `Fields::builder` answers kdl's. One that `build` used up
/// raises `IOError`, as Rust's move out of it would not compile.
impl RubyValue for NativeFormatConfigBuilder {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let native = native::<Obj<Self>>(value, "FormatConfigBuilder")?;
        value.funcall::<_, _, Value>("live!", ())?;
        Ok(Self(native.0.clone()))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        class(ruby, "FormatConfigBuilder")?.funcall("wrap", (ruby.obj_wrap(self),))
    }
}

impl RubyValue for KdlDiagnostic {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, class(&ruby, "KdlDiagnostic")?)?;
        let fields = module(&ruby, "Arguments")?.funcall("diagnostic_fields", (value,))?;
        parts::diagnostic_of(&ruby, fields)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let input = ruby.str_new(&self.input);
        input.freeze();
        module(ruby, "Arguments")?.funcall("diagnostic", (input, parts::diagnostic(ruby, &self)))
    }
}

/// `KdlError`, a Ruby exception, with each diagnostic's own input.
impl RubyValue for KdlError {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, class(&ruby, "KdlError")?)?;
        let input: String = value.funcall("input", ())?;
        let diagnostics: RArray = value.funcall("diagnostics", ())?;
        Ok(Self {
            input: input.into(),
            diagnostics: diagnostics
                .into_iter()
                .map(KdlDiagnostic::from_ruby)
                .collect::<Result<_, _>>()?,
        })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let diagnostics = ruby.ary_new();
        for diagnostic in self.diagnostics {
            diagnostics.push(diagnostic.into_ruby(ruby)?)?;
        }
        class(ruby, "KdlError")?.funcall(
            "new",
            (magnus::kwargs!(ruby, "input" => self.input.as_str(), "diagnostics" => diagnostics),),
        )
    }
}

/// The class `Error` of the module `name` of `Ferro::Kdl`.
fn error_class(ruby: &Ruby, name: &str) -> Result<RClass, Error> {
    module(ruby, name)?.const_get("Error")
}

/// `de::Error`, a Ruby exception. One the crate made holds the crate's value,
/// and one Ruby made with `new` stands for serde's `custom` error of its
/// message, as its `debug` does.
impl RubyValue for de::Error {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, error_class(&ruby, "De")?)?;
        let native: Option<Obj<NativeDeError>> = value.funcall("native", ())?;
        if let Some(error) = native.and_then(|native| native.0.get().cloned()) {
            return Ok(error);
        }
        let message: String = value.funcall("message", ())?;
        Ok(serde::de::Error::custom(message))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        error_class(ruby, "De")?.funcall("described", (parts::de_error(ruby, self)?,))
    }
}

/// `se::Error`, a Ruby exception, by its message, all it holds
/// (`src/se.rs:43-46`).
impl RubyValue for se::Error {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, error_class(&ruby, "Se")?)?;
        let message: String = value.funcall("message", ())?;
        Ok(serde::ser::Error::custom(message))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        error_class(ruby, "Se")?.funcall("new", (self.to_string(),))
    }
}

/// The exception that `error` stands for, which a function Ruby called
/// returns to raise it, or the one that making it raised.
fn raised(ruby: &Ruby, error: impl RubyValue) -> Error {
    error
        .into_ruby(ruby)
        .and_then(Exception::try_convert)
        .map_or_else(|raised| raised, Error::from)
}

/// Raises the `KdlError` ferro-kdl raises for the same fault.
impl Raise for KdlError {
    fn into_error(self, ruby: &Ruby) -> Error {
        raised(ruby, self)
    }
}

/// Raises the `De::Error` ferro-kdl raises for the same fault.
impl Raise for de::Error {
    fn into_error(self, ruby: &Ruby) -> Error {
        raised(ruby, self)
    }
}

/// Raises the `Se::Error` ferro-kdl raises for the same fault.
impl Raise for se::Error {
    fn into_error(self, ruby: &Ruby) -> Error {
        raised(ruby, self)
    }
}
