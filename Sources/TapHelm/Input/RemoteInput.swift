import Foundation
import IOKit.hid

final class RemoteInput {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private var devices: [IOHIDDevice] = []
    private var active: IOHIDDevice?
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private var running = false
    var connection: (Bool, String) -> Void = { _, _ in }
    var report: ([UInt8]) -> Void = { _ in }

    private static func owner(_ pointer: UnsafeMutableRawPointer?) -> RemoteInput {
        Unmanaged<RemoteInput>.fromOpaque(pointer!).takeUnretainedValue()
    }

    func start() {
        guard !running else { return }
        running = true
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerSetDeviceMatching(manager, ["VendorID": 0x4f7, "ProductID": 0x1234] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, status, _, device in
            guard status == 0 else { return }
            let input = RemoteInput.owner(context)
            guard input.running,
                  IOHIDDeviceGetProperty(device, "Product" as CFString) as? String == "HUAWEI Tripod Selfie Stick",
                  (IOHIDDeviceGetProperty(device, "Transport" as CFString) as? String)?.hasPrefix("Bluetooth") == true,
                  IOHIDDeviceConformsTo(device, 13, 4),
                  !input.devices.contains(device) else { return }
            input.devices.append(device)
            input.selectDevice()
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            let input = RemoteInput.owner(context)
            input.devices.removeAll { $0 == device }
            input.selectDevice()
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        if IOHIDManagerOpen(manager, 0) != 0 {
            stop()
            connection(false, "无法读取设备，请检查输入监控权限")
        }
    }

    private func selectDevice() {
        if let active {
            IOHIDDeviceRegisterInputReportCallback(active, buffer, 64, nil, nil)
            IOHIDDeviceClose(active, 0)
            self.active = nil
        }
        guard running, devices.count == 1, let device = devices.first else {
            connection(false, devices.count > 1 ? "请只连接一只华为遥控器" : "等待华为自拍杆连接")
            return
        }
        guard IOHIDDeviceOpen(device, 0) == 0 else {
            connection(false, "打开设备失败，请检查输入监控权限")
            return
        }
        active = device
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { context, status, sender, _, _, bytes, size in
            guard let context, let sender, status == 0, (1...64).contains(size) else { return }
            let input = RemoteInput.owner(context)
            guard let active = input.active, Unmanaged.passUnretained(active).toOpaque() == sender else { return }
            input.report(Array(UnsafeBufferPointer(start: bytes, count: size)))
        }, Unmanaged.passUnretained(self).toOpaque())
        connection(true, "已连接 · 请按中键确认模式")
    }

    func stop() {
        guard running else { return }
        running = false
        devices.removeAll()
        selectDevice()
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, 0)
    }

    deinit {
        stop()
        buffer.deallocate()
    }
}
