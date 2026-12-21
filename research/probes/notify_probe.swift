// Probe: which notification centre does each Reduce White Point change post on?
import Foundation
let ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW)
let ma = dlopen("/System/Library/Frameworks/MediaAccessibility.framework/MediaAccessibility", RTLD_NOW)
typealias GetB = @convention(c) () -> Bool
typealias SetB = @convention(c) (Bool) -> Void
let get = unsafeBitCast(dlsym(ax, "_AXSReduceWhitePointEnabled"), to: GetB.self)
let set = unsafeBitCast(dlsym(ax, "_AXSSetReduceWhitePointEnabled"), to: SetB.self)
let names = ["com.apple.accessibility.reduce.white.point", "com.apple.mediaaccessibility.displayFilterSettingsChanged"]
var hits: [String] = []
let centers: [(String, CFNotificationCenter)] = [
  ("darwin", CFNotificationCenterGetDarwinNotifyCenter()),
  ("distributed", CFNotificationCenterGetDistributedCenter()),
  ("local", CFNotificationCenterGetLocalCenter()),
]
for (label, c) in centers { for n in names {
  let tag = Unmanaged.passRetained("\(label):\(n)" as NSString).toOpaque()
  CFNotificationCenterAddObserver(c, tag, { _, obs, name, _, _ in
    let t = Unmanaged<NSString>.fromOpaque(obs!).takeUnretainedValue() as String
    print("received", t, (name?.rawValue as String?) ?? "")
  }, n as CFString, nil, .deliverImmediately)
}}
let was = get()
print("start enabled=\(was)")
set(!was)
RunLoop.main.run(until: Date().addingTimeInterval(1))
set(was)
RunLoop.main.run(until: Date().addingTimeInterval(1))
print("end enabled=\(get())")
