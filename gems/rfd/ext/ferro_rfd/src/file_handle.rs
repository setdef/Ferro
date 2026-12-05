// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! rfd's `FileHandle`, rebuilt from its path for each call
//! (`gems/rfd/docs/contributors/design.md`, "`FileHandle`"). On native platforms
//! it wraps only a path (rfd `src/file_handle/native.rs:8-10`), so the Ruby
//! `FileHandle` keeps the path and these functions run rfd's code on it.

use magnus::{Error, RString, Ruby, Value};
use rfd::FileHandle;

use crate::future::{Future, Output};
use crate::{capture, path_from_ruby, settle};

/// rfd's `FileHandle` for `path`, which rfd's `From<PathBuf>` makes under
/// `catch_unwind`, as every call into rfd runs.
fn handle(ruby: &Ruby, path: Value) -> Result<FileHandle, Error> {
    let path = path_from_ruby(path)?;
    settle(ruby, capture(|| FileHandle::from(path)))
}

/// `Native.file_name`: rfd's `FileHandle::file_name`, empty when the last
/// component is missing or not UTF-8 (`native.rs:20-27`).
pub fn file_name(ruby: &Ruby, path: Value) -> Result<String, Error> {
    let handle = handle(ruby, path)?;
    settle(ruby, capture(|| handle.file_name()))
}

/// `Native.file_handle_debug`: rfd's `Debug`, the path's (`native.rs:99-103`).
pub fn debug(ruby: &Ruby, path: Value) -> Result<String, Error> {
    let handle = handle(ruby, path)?;
    settle(ruby, capture(|| format!("{handle:?}")))
}

/// `Native.read`: rfd's `FileHandle::read`, as a `Future` of the bytes
/// (`native.rs:36-58`). When the future is first polled, rfd starts a
/// thread that reads the file, and the future unwraps what it read, so a
/// file that cannot be read panics in the poll (`native.rs:57`);
/// `Future#value` raises that as `Ferro::Rfd::Error`.
pub fn read(ruby: &Ruby, path: Value) -> Result<Future, Error> {
    let handle = handle(ruby, path)?;
    Ok(Future::new(
        Box::pin(async move { Output::Bytes(handle.read().await) }),
        false,
    ))
}

/// `Native.write`: rfd's `FileHandle::write`, as a `Future` that finishes
/// once the bytes are written (`native.rs:60-82`).
pub fn write(ruby: &Ruby, path: Value, data: RString) -> Result<Future, Error> {
    let handle = handle(ruby, path)?;
    let bytes = data.to_bytes().to_vec();
    Ok(Future::new(
        Box::pin(async move {
            let written = handle.write(&bytes).await;
            Output::Written(handle.path().to_owned(), written)
        }),
        false,
    ))
}
