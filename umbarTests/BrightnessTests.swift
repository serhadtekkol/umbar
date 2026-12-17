//
//  BrightnessTests.swift
//  umbarTests
//
//  Per-display brightness: DDC/CI framing for VCP 0x10, percent mapping,
//  the write coalescing gate and display-to-service matching. The IOKit
//  transfer (DDCService) is not exercised here.
//

import Testing

@Suite("DDCPacket", .timeLimit(.minutes(1)))
struct DDCPacketTests {
    @Test func getRequestFoldsBothAddressesIntoTheChecksum() {
        // 0x6E ^ 0x51 ^ 0x82 ^ 0x01 ^ 0x10 = 0xAC
        #expect(DDCPacket.getVCPRequest(0x10) == [0x82, 0x01, 0x10, 0xAC])
    }

    @Test func setRequestCarriesTheValueBigEndian() {
        let packet = DDCPacket.setVCPRequest(0x10, value: 0x0132)
        #expect(Array(packet.prefix(5)) == [0x84, 0x03, 0x10, 0x01, 0x32])
        #expect(packet[5] == packet.prefix(5).reduce(UInt8(0x6E ^ 0x51), ^))
    }

    /// Bytes captured from an LG ULTRAWIDE over the Mac mini's HDMI port.
    private let liveReply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x64, 0xA4]

    @Test func parsesARealReply() {
        #expect(DDCPacket.parseVCPReply(liveReply, expecting: 0x10) == .init(current: 100, maximum: 100))
    }

    @Test func rejectsWhatMonitorsWithoutDDCReturn() {
        var badChecksum = liveReply; badChecksum[10] ^= 0x01
        var unsupported = liveReply; unsupported[3] = 0x01
        var otherCode = liveReply; otherCode[4] = 0x12
        var zeroMax = liveReply; zeroMax[7] = 0
        zeroMax[10] = zeroMax[0..<10].reduce(UInt8(0x50), ^)
        for reply in [badChecksum, unsupported, otherCode, zeroMax,
                      [UInt8](repeating: 0, count: 11), [UInt8](repeating: 0xFF, count: 11),
                      Array(liveReply.prefix(10)), []] {
            #expect(DDCPacket.parseVCPReply(reply, expecting: 0x10) == nil)
        }
    }

    @Test func currentAboveMaximumIsClamped() {
        var reply = liveReply
        reply[9] = 0x70
        reply[10] = reply[0..<10].reduce(UInt8(0x50), ^)
        #expect(DDCPacket.parseVCPReply(reply, expecting: 0x10)?.current == 100)
    }

    @Test func fractionMapsToRawWithClamping() {
        #expect(DDCPacket.raw(fraction: 0.5, maximum: 100) == 50)
        #expect(DDCPacket.raw(fraction: 0.555, maximum: 100) == 56)
        #expect(DDCPacket.raw(fraction: -0.2, maximum: 100) == 0)
        #expect(DDCPacket.raw(fraction: 1.7, maximum: 100) == 100)
        #expect(DDCPacket.raw(fraction: .nan, maximum: 100) == 0)
        #expect(DDCPacket.raw(fraction: 1, maximum: 0xFFFF) == 0xFFFF)
        #expect(DDCPacket.fraction(raw: 25, maximum: 50) == 0.5)
        #expect(DDCPacket.fraction(raw: 10, maximum: 0) == 0)
    }
}

@Suite("CoalescingWriteGate", .timeLimit(.minutes(1)))
struct CoalescingWriteGateTests {
    @Test func aBurstSchedulesOneFlushAndTheLastValueWins() {
        var gate = CoalescingWriteGate<UInt16>()
        let scheduled = [gate.submit(10), gate.submit(20), gate.submit(30)]
        #expect(scheduled == [true, false, false])
        let first = gate.flush(), second = gate.flush()
        #expect(first == 30)
        #expect(second == nil)
    }

    @Test func aSubmitAfterAFlushSchedulesAgain() {
        var gate = CoalescingWriteGate<UInt16>()
        _ = gate.submit(1)
        _ = gate.flush()
        let scheduled = gate.submit(2)
        let value = gate.flush()
        #expect(scheduled)
        #expect(value == 2)
    }

    @Test func generationCountsEverySubmit() {
        var gate = CoalescingWriteGate<UInt16>()
        let before = gate.generation
        _ = gate.submit(1); _ = gate.submit(2)
        _ = gate.flush()
        #expect(gate.generation == before + 2)
    }
}

@Suite("DisplayMatch", .timeLimit(.minutes(1)))
struct DisplayMatchTests {
    private let lg = DisplayIdentity(vendor: 7789, model: 30576, serial: 62982)
    private let portable = DisplayIdentity(vendor: 10384, model: 5472, serial: 5472)

    @Test func exactIdentityWins() {
        #expect(DisplayMatch.index(of: lg, in: [portable, lg]) == 1)
    }

    @Test func serialMismatchFallsBackToTheOnlySameModel() {
        let noSerial = DisplayIdentity(vendor: 7789, model: 30576, serial: 0)
        #expect(DisplayMatch.index(of: noSerial, in: [portable, lg]) == 1)
    }

    @Test func twinMonitorsWithoutSerialsStayUnmatched() {
        let twinA = DisplayIdentity(vendor: 7789, model: 30576, serial: 1)
        let twinB = DisplayIdentity(vendor: 7789, model: 30576, serial: 2)
        let unknown = DisplayIdentity(vendor: 7789, model: 30576, serial: 0)
        #expect(DisplayMatch.index(of: unknown, in: [twinA, twinB]) == nil)
        #expect(DisplayMatch.index(of: portable, in: [twinA, twinB]) == nil)
    }
}
