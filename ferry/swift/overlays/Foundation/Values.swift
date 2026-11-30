// SPDX-License-Identifier: GPL-3.0-or-later
//
// Foundation's Swift names for its classes (freemac 1.227). On a Mac,
// Swift sees Notification, Locale, IndexSet and the like as structs of
// their own, each bridged to its NS class; Date, Data, URL and UUID are
// such structs here too (Date.swift, Data.swift, freemac 1.230), and so
// are Notification, Locale and TimeZone (ValueTypes.swift, 1.260). For the
// rest each name is still the NS class itself, so code that only makes
// one, passes it along and reads its properties compiles and runs as it
// would on a Mac, while code that relies on value semantics (copying on
// change, ==, <) doesn't compile yet. Written for Ferry.

public typealias ProcessInfo = NSProcessInfo
public typealias UserDefaults = NSUserDefaults
public typealias Bundle = NSBundle
public typealias FileManager = NSFileManager
public typealias NotificationCenter = NSNotificationCenter
public typealias Timer = NSTimer
public typealias RunLoop = NSRunLoop
public typealias Thread = NSThread

extension NSRunLoop.Mode {
    /// The modes by the names Swift code uses (the headers' names, such as
    /// NSRunLoopCommonModes, arrive as .commonModes and the like).
    public static var `default`: NSRunLoop.Mode { .defaultRunLoopMode }
    public static var common: NSRunLoop.Mode { .commonModes }
}

extension NSLocale {
    /// The locale of an identifier such as "en_US".
    public convenience init(identifier: String) { self.init(localeIdentifier: identifier) }
    public var identifier: String { localeIdentifier }
}

extension NSDictionary {
    /// The object for a key of any kind, a Swift string included, as
    /// Apple's overlay gives NSDictionary.
    public subscript(key: Any) -> Any? { object(forKey: key) }
}

// What `dict[key]` on an NSDictionary or NSMutableDictionary compiles to in
// an app built with Apple's SDK, whose overlay sends these messages from
// code it puts in the app itself (freemac 1.283, Maccy's Storage pane).
extension NSDictionary {
    /// The object for a key of any kind, or nil.
    @objc(__swift_objectForKeyedSubscript:)
    public final func __swift_objectForKeyedSubscript(_ key: Any) -> Any? {
        object(forKey: key as AnyObject)
    }
}

extension NSMutableDictionary {
    /// Sets the object for a key of any kind, its key copied as
    /// NSMutableDictionary's are; nil takes the key out.
    @objc(__swift_setObject:forKeyedSubscript:)
    public final func __swift_setObject(_ obj: Any?, forKeyedSubscript key: Any) {
        let k = key as AnyObject
        guard let obj else {
            removeObject(forKey: k)
            return
        }
        setObject(obj as AnyObject, forKey: k as! NSCopying)
    }
}
