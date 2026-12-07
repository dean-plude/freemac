/* SPDX-License-Identifier: GPL-3.0-or-later  (Ferry)
 * The TWAIN data source manager's one entry (freemac 1.391, OpenToonz).
 * Ferry has no scanners to offer through TWAIN, so every request fails
 * and the program goes on without one. The types are the ones the TWAIN
 * specification gives. */
#ifndef FERRY_TWAIN_H
#define FERRY_TWAIN_H
#include <stdint.h>

typedef uint16_t TW_UINT16;
typedef uint32_t TW_UINT32;
typedef void *TW_MEMREF;
typedef struct TW_IDENTITY *pTW_IDENTITY;

#define TWRC_SUCCESS 0
#define TWRC_FAILURE 1

#ifdef __cplusplus
extern "C" {
#endif
TW_UINT16 DSM_Entry(pTW_IDENTITY origin, pTW_IDENTITY dest, TW_UINT32 dg, TW_UINT16 dat, TW_UINT16 msg, TW_MEMREF data);
#ifdef __cplusplus
}
#endif
#endif
