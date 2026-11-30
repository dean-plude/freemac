// SPDX-License-Identifier: GPL-3.0-or-later
//
// The availability check that apps built with Xcode 26 call for each
// `if #available` (freemac 1.282, Maccy): the OS version or, for a Mac
// Catalyst app, the iOS version it runs as. Ferry's Macs have no Catalyst
// side, so this asks the plain OS version question.

@_semantics("availability.osversion")
@_effects(readnone)
public func _stdlib_isOSVersionAtLeastOrVariantVersionAtLeast(
  _ major: Builtin.Word,
  _ minor: Builtin.Word,
  _ patch: Builtin.Word,
  _ variantMajor: Builtin.Word,
  _ variantMinor: Builtin.Word,
  _ variantPatch: Builtin.Word
) -> Builtin.Int1 {
  return _stdlib_isOSVersionAtLeast(major, minor, patch)
}
