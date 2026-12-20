/* SPDX-License-Identifier: GPL-3.0-or-later
 * Stands in for Qt's Cocoa platform plugin in qt_plugin.m: built as
 * libqcocoa.dylib, it asks for the Metal device, as the plugin does when
 * it makes the layer of a window drawn with Metal. */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

int plugin_has_device(void)
{
    return MTLCreateSystemDefaultDevice() != nil;
}
