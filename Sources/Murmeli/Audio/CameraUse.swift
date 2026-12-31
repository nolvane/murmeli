import CoreMediaIO
import Foundation

/// Whether any camera of this Mac is in use (#310, D-163): one yes-or-no flag per camera from macOS's camera system, which
/// names no app and gives no picture. It needs no permission and starts no camera.
enum CameraUse {
    /// False without a camera or when a read fails. Blocks while macOS answers, so it runs off the main thread.
    static func isAnyRunning() -> Bool {
        var address = address(kCMIOHardwarePropertyDevices)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var cameras = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &cameras) == noErr else { return false }
        return cameras.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size).contains(where: isRunning)
    }

    private static func isRunning(_ camera: CMIOObjectID) -> Bool {
        var address = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
        var value: UInt32 = 0
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return CMIOObjectGetPropertyData(camera, &address, 0, nil, size, &used, &value) == noErr && value != 0
    }

    private static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector),
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }
}
