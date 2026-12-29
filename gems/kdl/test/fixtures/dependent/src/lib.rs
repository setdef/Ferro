// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroKdlDependent` with magnus's code. Its
//! functions take and make kdl's values as the Ruby objects ferro-kdl gives
//! its users, through the conversions of ferro-kdl's library, and call kdl's
//! code, so the extension imports both from the shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::Duration;

use ferro_kdl_dylib::ferro_kdl_core::format_config::Fields;
use ferro_kdl_dylib::gvl::deep;
use ferro_kdl_dylib::native::NativeFormatConfigBuilder;
use ferro_kdl_dylib::raise::Raise;
use ferro_kdl_dylib::values::read;
use ferro_kdl_dylib::RubyValue;
use kdl::{
    de, se, KdlDiagnostic, KdlDocument, KdlDocumentFormat, KdlEntry, KdlEntryFormat, KdlError,
    KdlIdentifier, KdlNode, KdlNodeFormat, KdlValue, NodeKey,
};
use magnus::{function, prelude::*, Error, Ruby, Value};

/// `value` as kdl's `T`, and that as a Ruby object again.
fn through<T: RubyValue>(ruby: &Ruby, value: Value) -> Result<Value, Error> {
    T::from_ruby(value)?.into_ruby(ruby)
}

/// `value`, whose type in kdl is the one named `name`, taken as kdl's value
/// and made again.
fn pass(ruby: &Ruby, name: String, value: Value) -> Result<Value, Error> {
    match name.as_str() {
        "KdlDocument" => through::<KdlDocument>(ruby, value),
        "KdlNode" => through::<KdlNode>(ruby, value),
        "KdlEntry" => through::<KdlEntry>(ruby, value),
        "KdlIdentifier" => through::<KdlIdentifier>(ruby, value),
        "KdlValue" => through::<KdlValue>(ruby, value),
        "NodeKey" => through::<NodeKey>(ruby, value),
        "KdlDocumentFormat" => through::<KdlDocumentFormat>(ruby, value),
        "KdlNodeFormat" => through::<KdlNodeFormat>(ruby, value),
        "KdlEntryFormat" => through::<KdlEntryFormat>(ruby, value),
        "FormatConfig" => through::<Fields>(ruby, value),
        "FormatConfigBuilder" => through::<NativeFormatConfigBuilder>(ruby, value),
        "KdlDiagnostic" => through::<KdlDiagnostic>(ruby, value),
        "KdlError" => through::<KdlError>(ruby, value),
        "De::Error" => through::<de::Error>(ruby, value),
        "Se::Error" => through::<se::Error>(ruby, value),
        _ => Err(Error::new(ruby.exception_arg_error(), name)),
    }
}

/// The names of `document`'s nodes, by kdl's code, read where Ruby holds it.
fn names(ruby: &Ruby, document: Value) -> Result<Vec<String>, Error> {
    read(ruby, document, |document: &KdlDocument| {
        document
            .nodes()
            .iter()
            .map(|node| node.name().value().to_owned())
            .collect()
    })
}

/// `document`'s text, by kdl's `Display`, which recurses once a level.
fn text(ruby: &Ruby, document: Value) -> Result<String, Error> {
    read(ruby, document, KdlDocument::to_string)
}

/// The document kdl's `parse` answers for `text`, as this gem's build of kdl
/// reads it, or kdl's error raised.
fn parse(ruby: &Ruby, text: String) -> Result<Value, Error> {
    match deep(ruby, move || KdlDocument::parse(&text))? {
        Ok(document) => document.into_ruby(ruby),
        Err(error) => Err(error.into_error(ruby)),
    }
}

/// The numbers kdl's `de::from_str` reads from `text`, or its error raised.
fn numbers(ruby: &Ruby, text: String) -> Result<HashMap<String, u16>, Error> {
    deep(ruby, move || de::from_str::<HashMap<String, u16>>(&text))?
        .map_err(|error| error.into_error(ruby))
}

/// kdl's text for a number no KDL document holds alone, whose error is
/// raised.
fn unwritable(ruby: &Ruby) -> Result<String, Error> {
    deep(ruby, || se::to_string(&7))?.map_err(|error| error.into_error(ruby))
}

/// A call into kdl that panics.
fn panicking(ruby: &Ruby) -> Result<(), Error> {
    deep(ruby, || panic!("boom"))
}

static GO: AtomicBool = AtomicBool::new(false);

/// A call that ends once `let_go` has run, which takes another Ruby thread.
fn wait(ruby: &Ruby) -> Result<(), Error> {
    deep(ruby, || {
        while !GO.load(Ordering::SeqCst) {
            thread::sleep(Duration::from_millis(1));
        }
    })
}

fn let_go() {
    GO.store(true, Ordering::SeqCst);
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroKdlDependent")?;
    module.define_singleton_method("pass", function!(pass, 2))?;
    module.define_singleton_method("names", function!(names, 1))?;
    module.define_singleton_method("text", function!(text, 1))?;
    module.define_singleton_method("parse", function!(parse, 1))?;
    module.define_singleton_method("numbers", function!(numbers, 1))?;
    module.define_singleton_method("unwritable", function!(unwritable, 0))?;
    module.define_singleton_method("panicking", function!(panicking, 0))?;
    module.define_singleton_method("wait", function!(wait, 0))?;
    module.define_singleton_method("let_go", function!(let_go, 0))?;
    Ok(())
}
