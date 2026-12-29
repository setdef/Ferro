// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The calls of rfd's `FileHandle`, which on native platforms wraps only a
//! path (rfd `src/file_handle/native.rs:8-10`).

use ferro_rfd_core::future::Output;
use rfd::FileHandle;

use crate::future::Future;

/// rfd's `FileHandle::read`, as a `Future` of the bytes (`native.rs:36-58`).
///
/// When the future is first polled, rfd starts a thread that reads the file,
/// and the future unwraps what it read, so a file that cannot be read panics
/// in the poll (`native.rs:57`), which [`Future::wait`] raises as
/// `Ferro::Rfd::Error`.
#[must_use]
pub fn read(handle: FileHandle) -> Future {
    Future::new(
        Box::pin(async move { Output::Bytes(handle.read().await) }),
        false,
    )
}

/// rfd's `FileHandle::write`, as a `Future` that finishes once `bytes` are
/// written (`native.rs:60-82`).
#[must_use]
pub fn write(handle: FileHandle, bytes: Vec<u8>) -> Future {
    Future::new(
        Box::pin(async move {
            let written = handle.write(&bytes).await;
            Output::Written(handle.path().to_owned(), written)
        }),
        false,
    )
}
