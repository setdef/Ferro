/*
 * SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
 * SPDX-License-Identifier: MIT OR Apache-2.0
 */

/*
 * Loads the unwinder of a Linux with musl, GCC's, where the system has one,
 * before Ruby loads ferro-std's extension.
 *
 * It is an extension of its own, which only builds for musl have: musl's
 * loader looks beside ferro-std's extension, where the gem carries LLVM's
 * unwinder, before it looks where the system's libraries are. With the
 * system's already in the process, the loader takes that one. It is C, so
 * that it neither needs std nor holds a copy of any of it
 * (gems/std/docs/contributors/design.md, "The unwinder on musl").
 */

#include <dlfcn.h>
#include <ruby.h>

/*
 * Nothing reads what dlopen answers: a system without the library is what the
 * gem carries LLVM's for.
 */
RUBY_FUNC_EXPORTED void
Init_ferro_std_system_unwinder(void)
{
    dlopen("libgcc_s.so.1", RTLD_NOW | RTLD_LOCAL);
}
