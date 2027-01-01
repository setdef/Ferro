/*
 * SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
 * SPDX-License-Identifier: MIT OR Apache-2.0
 */

/*
 * Ferro::Std::Native.load_library, the Windows call that loads each DLL a
 * Ferro gem carries beside its extension before Ruby loads the extension.
 *
 * It is an extension of its own, which only Windows builds have: ferro-std's
 * extension imports std's DLL, so Windows can't load that extension until
 * this call has loaded the DLL. It is C, so that it neither imports std nor
 * holds a copy of any of it (gems/std/docs/contributors/design.md, "The
 * extension that loads DLLs").
 */

#include <ruby.h>
#include <windows.h>

/*
 * Loads the DLL at +path+, and answers 0, or Windows' error code. The DLL
 * stays loaded for as long as the process runs, since extensions import it.
 *
 * Windows looks for what the DLL imports beside the DLL and in the folders a
 * process that has limited its DLL search still searches, and never in PATH
 * or the current folder. The first flag needs a full path with backslashes
 * (Microsoft's reference for LoadLibraryExW).
 */
static VALUE
load_library(VALUE self, VALUE path)
{
    const DWORD search = LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS;
    const char *utf8;
    WCHAR *wide;
    VALUE buffer;
    int length;
    DWORD error = 0;

    (void)self;
    FilePathValue(path);
    /* UTF-8 on Windows, which Ruby's own file calls convert from too. */
    path = rb_str_encode_ospath(path);
    utf8 = StringValueCStr(path);
    length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, -1, NULL, 0);
    if (length == 0) return ULONG2NUM(GetLastError());

    wide = ALLOCV_N(WCHAR, buffer, length);
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, -1, wide, length);
    RB_GC_GUARD(path);
    if (LoadLibraryExW(wide, NULL, search) == NULL) error = GetLastError();
    ALLOCV_END(buffer);
    return ULONG2NUM(error);
}

RUBY_FUNC_EXPORTED void
Init_ferro_std_load_library(void)
{
    VALUE gem = rb_define_module_under(rb_define_module("Ferro"), "Std");

    rb_define_singleton_method(rb_define_module_under(gem, "Native"), "load_library", load_library, 1);
}
