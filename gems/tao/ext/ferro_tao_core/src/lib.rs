// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The part of ferro-tao's native layer that calls nothing in Ruby
//! (`gems/tao/docs/contributors/design.md`, "The crates"). It links no
//! Ruby, so its unit tests build a test binary of their own.

pub mod dpi;
pub mod keyboard;
pub mod panic;
pub mod raw;
pub mod thread_bound;
