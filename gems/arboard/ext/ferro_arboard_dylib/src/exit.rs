// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The process's exit, which waits for each clipboard still dropping on a
//! thread of its own (`ferro_arboard_core`'s `background_drop.rs`).

use std::panic;

use ferro_arboard_core::background_drop;
use magnus::Ruby;

/// What Ruby calls once its VM is gone: it touches nothing of Ruby's, and
/// catches a panic, which cannot unwind out of an `extern "C"` function.
extern "C" fn finish(_vm: *mut rb_sys::ruby_vm_t) {
    if background_drop::in_loading_process() {
        let _ = panic::catch_unwind(|| background_drop::DROPS.finish());
    }
}

/// Has Ruby wait, as its VM is destroyed, for every clipboard still
/// dropping on a thread of its own, whichever gem made it.
///
/// So the contents reach a clipboard manager at exit, as they did when a
/// clipboard dropped in the free function.
///
/// ferro-arboard's extension calls this as Ruby loads it, before any other
/// gem's that uses this library, so another gem's doesn't.
pub fn finish_drops_at_exit(_ruby: &Ruby) {
    background_drop::loaded();
    let hook: unsafe extern "C" fn(*mut rb_sys::ruby_vm_t) = finish;
    // SAFETY: `ruby_vm_at_exit` is Ruby's public API for a function to run
    // when the VM is destroyed (`include/ruby/vm.h:34-50` at Ruby v4.0.9).
    // It allocates a list node with Ruby's allocator (`vm.c:1006-1014`), so
    // it needs the GVL, which a `&Ruby` stands for, on the main Ractor, where
    // Ruby loads an extension. Ruby runs the function from `ruby_vm_destruct`
    // (`vm.c:3417`), which `rb_ec_cleanup` calls after `rb_ec_finalize` has
    // freed every object, and so dropped every clipboard (`eval.c:268-276`),
    // with no execution context left. `finish` reads no Ruby value, touches
    // only std's `Mutex` and `Condvar`, and never unwinds. A process that
    // exits with `exit!`, or crashes, runs neither the frees nor this.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::ruby_vm_at_exit(Some(hook));
    }
}
