/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * <err.h>: messages after the program's name, as the Mac's err(3) man page
 * describes them (freemac 1.NEXT). */
#ifndef _ERR_H_
#define _ERR_H_
#include <stdarg.h>
void err(int status, const char *fmt, ...) __attribute__((noreturn, format(printf, 2, 3)));
void errx(int status, const char *fmt, ...) __attribute__((noreturn, format(printf, 2, 3)));
void errc(int status, int code, const char *fmt, ...) __attribute__((noreturn, format(printf, 3, 4)));
void verr(int status, const char *fmt, va_list ap) __attribute__((noreturn));
void verrx(int status, const char *fmt, va_list ap) __attribute__((noreturn));
void verrc(int status, int code, const char *fmt, va_list ap) __attribute__((noreturn));
void warn(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
void warnx(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
void warnc(int code, const char *fmt, ...) __attribute__((format(printf, 2, 3)));
void vwarn(const char *fmt, va_list ap);
void vwarnx(const char *fmt, va_list ap);
void vwarnc(int code, const char *fmt, va_list ap);
#endif
