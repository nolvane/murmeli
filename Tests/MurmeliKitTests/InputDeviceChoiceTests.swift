import MurmeliKit
import Testing

@Suite("Choosing the microphone to record from")
struct InputDeviceChoiceTests {
    private func device(_ uid: String, alive: Bool = true, channels: Int = 1) -> InputDeviceChoice.Device {
        InputDeviceChoice.Device(uid: uid, isAlive: alive, inputChannels: channels)
    }

    @Test("Without any input device there is no microphone")
    func noDevices() {
        #expect(InputDeviceChoice.choose(preferredUID: nil, defaultUID: nil, devices: []) == .none)
        #expect(InputDeviceChoice.choose(preferredUID: "usb", defaultUID: nil, devices: []) == .none)
    }

    @Test("Devices that are gone or cannot record don't count as a microphone")
    func unusableDevices() {
        let devices = [device("dead", alive: false), device("speaker", channels: 0)]
        #expect(InputDeviceChoice.choose(preferredUID: "dead", defaultUID: "speaker", devices: devices) == .none)
    }

    @Test("The microphone chosen in Settings is used while it is connected")
    func preferredUsable() {
        let devices = [device("builtin"), device("usb")]
        #expect(InputDeviceChoice.choose(preferredUID: "usb", defaultUID: "builtin", devices: devices) == .preferred("usb"))
    }

    @Test("A chosen microphone that is unplugged falls back to the system default")
    func preferredGone() {
        let devices = [device("builtin")]
        #expect(InputDeviceChoice.choose(preferredUID: "usb", defaultUID: "builtin", devices: devices) == .systemDefault)
        #expect(InputDeviceChoice.choose(preferredUID: nil, defaultUID: "builtin", devices: devices) == .systemDefault)
    }

    @Test("A system default that cannot record means no microphone, even if another device is listed")
    func defaultUnusable() {
        let devices = [device("builtin", alive: false), device("other")]
        #expect(InputDeviceChoice.choose(preferredUID: nil, defaultUID: "builtin", devices: devices) == .none)
        #expect(InputDeviceChoice.choose(preferredUID: nil, defaultUID: nil, devices: devices) == .none)
    }

    @Test("A virtual device that can record counts as a microphone")
    func virtualDevice() {
        let devices = [device("virtual-call-mic", channels: 2)]
        #expect(InputDeviceChoice.choose(preferredUID: nil, defaultUID: "virtual-call-mic", devices: devices)
                == .systemDefault)
    }
}
