//
//  DDCService.swift
//  boringNotch
//
//  DDC/CI brightness for external monitors on Apple Silicon, through the
//  private IOAVService I2C calls (the route MonitorControl and m1ddc use).
//  Runs in the app process: umbar is not sandboxed, and IOAVService needs no
//  entitlement there, so the XPC helper is not involved.
//
//  Every I2C transfer goes through one serial queue. Monitors answer DDC
//  slowly and some lock up when a read and a write interleave.
//

import CoreGraphics
import Foundation
import IOKit
import os

final class DDCService: @unchecked Sendable {
    static let shared = DDCService()

    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias TransferFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private let queue = DispatchQueue(label: "umbar.ddc", qos: .userInitiated)
    private let log = Logger(subsystem: "umbar", category: "DDC")
    private let create: CreateFn?
    private let readI2C: TransferFn?
    private let writeI2C: TransferFn?
    /// AV services by display, rebuilt by `scan`. Touched on `queue` only.
    private var services: [CGDirectDisplayID: CFTypeRef] = [:]

    /// Write-to-read gap: the monitor needs time to prepare its reply.
    private let replyDelay: useconds_t = 50_000
    private let readAttempts = 3

    private init() {
        // dlsym rather than @_silgen_name: on Intel or a future macOS without
        // these symbols, DDC is reported unsupported instead of failing to load.
        let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
        create = dlsym(handle, "IOAVServiceCreateWithService").map { unsafeBitCast($0, to: CreateFn.self) }
        readI2C = dlsym(handle, "IOAVServiceReadI2C").map { unsafeBitCast($0, to: TransferFn.self) }
        writeI2C = dlsym(handle, "IOAVServiceWriteI2C").map { unsafeBitCast($0, to: TransferFn.self) }
    }

    /// Pairs `displays` with their AV services, then reads each one's
    /// brightness. Calls back on the main queue; a display missing from the
    /// result has no working DDC.
    func readAll(_ displays: [CGDirectDisplayID],
                 completion: @escaping @Sendable ([CGDirectDisplayID: DDCPacket.VCPValue]) -> Void) {
        queue.async { [self] in
            scan(displays)
            var values: [CGDirectDisplayID: DDCPacket.VCPValue] = [:]
            for id in displays {
                if let value = readBrightness(id) { values[id] = value }
            }
            DispatchQueue.main.async { completion(values) }
        }
    }

    /// Writes a raw VCP 0x10 value; fire-and-forget, as DDC sets carry no ack.
    func write(_ raw: UInt16, to display: CGDirectDisplayID) {
        queue.async { [self] in
            guard let writeI2C, let service = services[display] else { return }
            var packet = DDCPacket.setVCPRequest(DDCPacket.brightnessCode, value: raw)
            let result = writeI2C(service, DDCPacket.chipAddress, DDCPacket.dataAddress, &packet, UInt32(packet.count))
            if result != kIOReturnSuccess {
                log.error("DDC write failed: \(result, privacy: .public)")
            }
            // Back-to-back sets inside ~10 ms are dropped by some scalers.
            usleep(10_000)
        }
    }

    // MARK: - Queue-only

    /// Walks the service plane in order: each IOMobileFramebufferShim carries
    /// the monitor's ProductAttributes, and the next external DCPAVServiceProxy
    /// is that framebuffer's DDC endpoint.
    private func scan(_ displays: [CGDirectDisplayID]) {
        services = [:]
        guard let create else { return }
        var iterator = io_iterator_t()
        guard IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane,
                                       IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }

        var identities: [DisplayIdentity] = []
        var avServices: [CFTypeRef] = []
        var lastIdentity: DisplayIdentity?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            if IOObjectConformsTo(entry, "IOMobileFramebufferShim") != 0 {
                lastIdentity = identity(of: entry)
            } else if IOObjectConformsTo(entry, "DCPAVServiceProxy") != 0,
                      property(entry, "Location") as? String == "External",
                      let identity = lastIdentity,
                      let service = create(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                identities.append(identity)
                avServices.append(service)
                lastIdentity = nil
            }
        }
        for id in displays where CGDisplayIsBuiltin(id) == 0 {
            let display = DisplayIdentity(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                                          serial: CGDisplaySerialNumber(id))
            if let index = DisplayMatch.index(of: display, in: identities) {
                services[id] = avServices[index]
            }
        }
    }

    private func readBrightness(_ display: CGDirectDisplayID) -> DDCPacket.VCPValue? {
        guard let readI2C, let writeI2C, let service = services[display] else { return nil }
        for _ in 0..<readAttempts {
            var request = DDCPacket.getVCPRequest(DDCPacket.brightnessCode)
            guard writeI2C(service, DDCPacket.chipAddress, DDCPacket.dataAddress, &request, UInt32(request.count))
                    == kIOReturnSuccess else { continue }
            usleep(replyDelay)
            var reply = [UInt8](repeating: 0, count: DDCPacket.replyLength)
            guard readI2C(service, DDCPacket.chipAddress, DDCPacket.dataAddress, &reply, UInt32(reply.count))
                    == kIOReturnSuccess else { continue }
            if let value = DDCPacket.parseVCPReply(reply, expecting: DDCPacket.brightnessCode) { return value }
        }
        return nil
    }

    private func identity(of entry: io_registry_entry_t) -> DisplayIdentity? {
        guard let attributes = property(entry, "DisplayAttributes") as? [String: Any],
              let product = attributes["ProductAttributes"] as? [String: Any],
              let vendor = (product["LegacyManufacturerID"] as? NSNumber)?.uint32Value,
              let model = (product["ProductID"] as? NSNumber)?.uint32Value
        else { return nil }
        let serial = (product["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
        return DisplayIdentity(vendor: vendor, model: model, serial: serial)
    }

    private func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
