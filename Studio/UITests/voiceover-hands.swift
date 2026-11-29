// The hands of the VoiceOver walk (voiceover.sh), which runs only in a virtual machine:
//
//   voiceover-hands key CODE [ctrl] [opt] [shift] [cmd]   presses a key as a person does, each
//                                                         modifier pressed first and let go after
//   voiceover-hands allow                                 answers Allow in the system's dialog that
//                                                         asks whether this may control another app
//
// VoiceOver reads its commands from the modifier keys' own presses, so a key event that only
// carries the flags is not taken as one. The dialog is answered through the accessibility API,
// for which the process that runs this has been given Accessibility.
//
// It is built by voiceover.sh with VOICEOVER_HANDS defined; the UI tests' bundle, which compiles
// every Swift file of this folder, builds nothing of it.
#if VOICEOVER_HANDS
import ApplicationServices
import CoreGraphics
import Foundation

let source = CGEventSource(stateID: .hidSystemState)

func post(_ key: CGKeyCode, down: Bool, flags: CGEventFlags) {
    let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)!
    event.flags = flags
    event.post(tap: .cghidEventTap)
    usleep(30_000)
}

func press(_ code: CGKeyCode, _ modifiers: ArraySlice<String>) {
    let known: [String: (CGKeyCode, CGEventFlags)] = [
        "ctrl": (59, .maskControl), "opt": (58, .maskAlternate), "shift": (56, .maskShift), "cmd": (55, .maskCommand),
    ]
    let held = modifiers.compactMap { known[$0] }
    var flags: CGEventFlags = []
    for (key, flag) in held {
        flags.insert(flag)
        post(key, down: true, flags: flags)
    }
    var keyFlags = flags
    // The arrow keys carry these flags of their own.
    if (123...126).contains(code) { keyFlags.insert([.maskNumericPad, .maskSecondaryFn]) }
    post(code, down: true, flags: keyFlags)
    usleep(40_000)
    post(code, down: false, flags: keyFlags)
    for (key, flag) in held.reversed() {
        flags.remove(flag)
        post(key, down: false, flags: flags)
    }
}

/// Presses the button titled Allow in a window of UserNotificationCenter, the process that asks
/// whether one app may control another. Exits 0 if it pressed one and 1 if there was none.
func allow() -> Int32 {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let pids = Set(list.filter { ($0[kCGWindowOwnerName as String] as? String) == "UserNotificationCenter" }
        .compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
    for pid in pids {
        let app = AXUIElementCreateApplication(pid)
        var found: AXUIElement?
        func walk(_ element: AXUIElement, _ depth: Int) {
            guard found == nil, depth < 12 else { return }
            var role: CFTypeRef?
            var title: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
            AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title)
            if role as? String == kAXButtonRole, title as? String == "Allow" {
                found = element
                return
            }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
            for child in (children as? [AXUIElement]) ?? [] { walk(child, depth + 1) }
        }
        walk(app, 0)
        if let button = found, AXUIElementPerformAction(button, kAXPressAction as CFString) == .success { return 0 }
    }
    return 1
}

@main
enum VoiceOverHands {
    static func main() {
        let args = CommandLine.arguments
        switch args.count > 1 ? args[1] : "" {
        case "key" where args.count > 2:
            press(CGKeyCode(Int(args[2])!), args.dropFirst(3))
        case "allow":
            exit(allow())
        default:
            FileHandle.standardError.write("usage: voiceover-hands key CODE [ctrl] [opt] [shift] [cmd] | allow\n".data(using: .utf8)!)
            exit(64)
        }
    }
}
#endif
