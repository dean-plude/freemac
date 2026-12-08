/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry SDK: NetFS, the calls that mount a network share (freemac 1.400,
 * Ferry 0.216.0). Written for freemac from Apple's public documentation;
 * not Apple's header. Served from Foundation's file (foundation/NetFS.m).
 *
 * A file: URL is already on this computer: it "mounts" at its own folder.
 * smb:, afp:, nfs:, ftp:, sftp:, dav: and davs: shares are mounted the
 * desktop's way, by GIO's "gio mount" (GVfs), when it is installed; the
 * share then appears under the session's GVfs folder, and that folder is
 * the mount point given back. AFP, which Linux doesn't speak, and any
 * other scheme answer ENOTSUP, and no GIO at all answers ENOTSUP too. A
 * failed mount answers EAUTH when GIO says the name or password was wrong,
 * and ENETUNREACH otherwise. Nothing asks for a password on screen: an app
 * that gives none mounts as a guest. $FERRY_NETFS_GIO names another
 * program to run in place of gio (the tests' stand-in). */
#ifndef _FERRY_NETFS_H_
#define _FERRY_NETFS_H_
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>

__FERRY_BEGIN
typedef void *AsyncRequestID;
typedef void (^NetFSMountURLBlock)(int status, AsyncRequestID requestID, CFArrayRef mountpoints);

/* open options */
extern const CFStringRef kNetFSUseGuestKey;
extern const CFStringRef kNetFSAllowLoopbackKey;
extern const CFStringRef kNetFSNoUserPreferencesKey;
extern const CFStringRef kNetFSForceNewSessionKey;
extern const CFStringRef kNetFSUseAuthenticationInfoKey;
extern const CFStringRef kNetFSAuthenticationInfoKey;
extern const CFStringRef kNAUIOptionKey;
extern const CFStringRef kNAUIOptionNoUI;
extern const CFStringRef kNAUIOptionAllowUI;
extern const CFStringRef kNAUIOptionForceUI;
/* mount options */
extern const CFStringRef kNetFSMountFlagsKey;
extern const CFStringRef kNetFSAllowSubMountsKey;
extern const CFStringRef kNetFSSoftMountKey;
extern const CFStringRef kNetFSMountAtMountDirKey;
extern const CFStringRef kNetFSMountedWithAuthenticationInfoKey;

/* Mounts URL and gives the mount points (an array of path strings, the
 * caller's to release) in *mountpoints; 0, or an errno value. */
int NetFSMountURLSync(CFURLRef url, CFURLRef mountpath, CFStringRef user, CFStringRef passwd,
                      CFMutableDictionaryRef open_options, CFMutableDictionaryRef mount_options,
                      CFArrayRef *mountpoints);
/* The same, on another thread; MOUNT_REPORT runs on DISPATCHQ (the main
 * queue when NULL) with the outcome. */
int NetFSMountURLAsync(CFURLRef url, CFURLRef mountpath, CFStringRef user, CFStringRef passwd,
                       CFMutableDictionaryRef open_options, CFMutableDictionaryRef mount_options,
                       AsyncRequestID *requestID, dispatch_queue_t dispatchq, NetFSMountURLBlock mount_report);
/* A mount not yet reported isn't reported: its block runs with ECANCELED. */
int NetFSMountURLCancel(AsyncRequestID requestID);
/* The share a folder of GVfs's came from, or NULL for any other folder. */
CFURLRef NetFSCopyURLForRemountingVolume(CFURLRef localPathURL);
/* A UTF-8 copy of STRING, the caller's to free(). */
char *NetFSCFStringtoCString(CFStringRef string);
__FERRY_END
#endif
