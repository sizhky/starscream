import CoreGraphics
import Foundation

public func applicationAtPoint(
    _ location: CGPoint,
    windows: [[String: Any]],
    applicationsByProcess: [pid_t: String]
) -> String? {
    let topWindow = windows.first { window in
        guard let layer = window[kCGWindowLayer as String] as? Int,
              layer == 0,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(
                dictionaryRepresentation: bounds as CFDictionary
              )
        else {
            return false
        }
        return frame.contains(location)
    }
    guard let owner = topWindow?[kCGWindowOwnerPID as String] as? pid_t else {
        return nil
    }
    return applicationsByProcess[owner]
}
