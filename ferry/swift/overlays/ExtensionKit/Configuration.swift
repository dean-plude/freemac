// SPDX-License-Identifier: GPL-3.0-or-later
//
// Ferry's Swift overlay for ExtensionKit (freemac 1.280, Ferry 0.103.0):
// the extension and scene a host view controller shows, as Apple's
// ExtensionKit documentation describes them. Ferry runs no app extensions,
// so the host keeps the configuration and goes on showing its placeholder.
// Written for Ferry.

@_exported import ExtensionKit
import ExtensionFoundation
import ObjectiveC

private final class _ConfigurationBox {
    let value: EXHostViewController.Configuration
    init(_ v: EXHostViewController.Configuration) { value = v }
}

nonisolated(unsafe) private var _configurationKey: UInt8 = 0

extension EXHostViewController {
    /// The extension a host shows, and which of its scenes.
    public struct Configuration {
        public var appExtension: AppExtensionIdentity
        public var sceneID: String
        public init(appExtension: AppExtensionIdentity, sceneID: String) {
            self.appExtension = appExtension
            self.sceneID = sceneID
        }
    }

    public var configuration: Configuration? {
        get { (objc_getAssociatedObject(self, &_configurationKey) as? _ConfigurationBox)?.value }
        set {
            objc_setAssociatedObject(self, &_configurationKey, newValue.map { _ConfigurationBox($0) },
                                     .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}
