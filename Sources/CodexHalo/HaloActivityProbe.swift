import AppKit
import CodexHaloCore
import CoreAudio

/// Reads the user's current state for `HaloAttention.decide`.
@MainActor
enum HaloActivityProbe {
    static func activity(target bundleIdentifier: String) -> HaloActivity {
        var activity = HaloActivity()
        activity.screenLocked = screenLocked
        activity.targetFrontmost =
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleIdentifier
        activity.secondsSinceKeyDown = secondsSince(.keyDown)
        activity.secondsSinceInput = secondsSince(CGEventType(rawValue: ~0)!)
        activity.microphoneInUse = microphoneInUse
        return activity
    }

    private static func secondsSince(_ type: CGEventType) -> TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
    }

    private static var screenLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// A call or meeting app holds the default input device.
    private static var microphoneInUse: Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        ) == noErr else { return false }
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr
        else { return false }
        return running != 0
    }
}
