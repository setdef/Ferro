// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! rfd's `FileHandle`, rebuilt from its path for each call. On native
//! platforms it wraps only a path (rfd `src/file_handle/native.rs:8-10`), so the Ruby
//! `FileHandle` keeps the path and these functions run rfd's code on it.

use ferro_rfd_core::capture;
use ferro_rfd_dylib::{debug_text, file_handle, memory, path_from_ruby, settle, Future};
use magnus::{Error, RString, Ruby, Value};
use rfd::FileHandle;

/// rfd's `FileHandle` for `path`, which rfd's `From<PathBuf>` makes under
/// `catch_unwind`, as every call into rfd runs.
fn handle(ruby: &Ruby, path: Value) -> Result<FileHandle, Error> {
    let path = path_from_ruby(ruby, path)?;
    settle(ruby, capture(|| FileHandle::from(path)))
}

/// `Native.file_name`: rfd's `FileHandle::file_name`, empty when the last
/// component is missing or not UTF-8 (`native.rs:20-27`).
pub fn file_name(ruby: &Ruby, path: Value) -> Result<RString, Error> {
    let handle = handle(ruby, path)?;
    let name = settle(ruby, capture(|| handle.file_name()))?;
    memory::utf8_str(ruby, &name)
}

/// `Native.file_handle_debug`: rfd's `Debug`, the path's (`native.rs:99-103`).
pub fn debug(ruby: &Ruby, path: Value) -> Result<RString, Error> {
    let handle = handle(ruby, path)?;
    debug_text(ruby, &handle)
}

/// `Native.read`: rfd's `FileHandle::read`, as a `Future` of the bytes.
pub fn read(ruby: &Ruby, path: Value) -> Result<Future, Error> {
    Ok(file_handle::read(handle(ruby, path)?))
}

/// `Native.write`: rfd's `FileHandle::write`, as a `Future` that finishes
/// once the bytes are written. The one copy of `data` is the buffer the
/// future owns, made before this returns, so a later change to the caller's
/// String reaches nothing, and none is made only to be read into another
/// (`gems/rfd/docs/contributors/design.md`, "Running out of memory").
pub fn write(ruby: &Ruby, path: Value, data: RString) -> Result<Future, Error> {
    let handle = handle(ruby, path)?;
    Ok(file_handle::write(handle, memory::owned_bytes(ruby, data)?))
}
