// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! A Ruby `Parser` as the spec it reads and its options, which usage's
//! `Parser<'a>` borrows and keeps to itself (usage-lib 7.6.0
//! `src/parse.rs:733-779`).

use std::collections::HashMap;
use std::sync::Arc;

use ferro_usage_lib_core::parse::Options;
use magnus::{prelude::*, Error, Ruby, TryConvert, Value};
use usage::{Parser, Spec};

use crate::from_ruby::{instance, FromRuby};
use crate::native::owned_shared;
use crate::spec::RSpec;
use crate::to_ruby::{at, ToRuby};

/// What a Ruby `Parser` holds.
#[derive(Clone, Debug)]
pub struct Parsing {
    /// The spec the parser reads a command line by.
    pub spec: Arc<Spec>,
    /// What `with_env` and the parser's other methods chose.
    pub options: Options,
}

impl Parsing {
    /// usage's parser, of the spec this holds.
    #[must_use]
    pub fn parser(&self) -> Parser<'_> {
        self.options.clone().parser(&self.spec)
    }
}

/// What a Ruby `Parser` keeps, as it answers it: the spec, the environment
/// and the mounts' outputs it was given, and whether it runs commands.
type Parts = (
    Value,
    Option<HashMap<String, String>>,
    Option<HashMap<String, String>>,
    bool,
);

/// A Ruby `Parser` that a parse used up raises `IOError`, as Rust's move out
/// of one would not compile.
impl FromRuby for Parsing {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Parse::Parser")?;
        let (spec, env, mount_outputs, run_commands): Parts = value.funcall("parts", ())?;
        Ok(Self {
            spec: <&RSpec>::try_convert(spec)?.0.get(ruby)?,
            options: Options {
                env,
                mount_outputs,
                run_commands,
            },
        })
    }
}

impl ToRuby for Parsing {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let spec = owned_shared::<RSpec>(ruby, Arc::clone(&self.spec));
        let parser: Value = at(ruby, "Parse::Parser")?.funcall("new", (spec,))?;
        if let Some(env) = &self.options.env {
            parser.funcall::<_, _, Value>("with_env", (env.clone(),))?;
        }
        if let Some(outputs) = &self.options.mount_outputs {
            parser.funcall::<_, _, Value>("with_mount_outputs", (outputs.clone(),))?;
        }
        if !self.options.run_commands {
            parser.funcall::<_, _, Value>("without_running_commands", ())?;
        }
        Ok(parser)
    }
}
