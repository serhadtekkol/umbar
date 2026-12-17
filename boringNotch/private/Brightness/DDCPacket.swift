//
//  DDCPacket.swift
//  boringNotch
//
//  Pure DDC/CI (VESA MCCS) framing for VCP 0x10, brightness. No IOKit here
//  so the encoding, reply validation and percent mapping run in umbarTests.
//
//  Wire format, as sent through IOAVServiceWriteI2C(service, 0x37, 0x51, …):
//  the I2C layer supplies the destination (0x6E) and the sub-address 0x51
//  is the source byte, so both are folded into the checksum but not sent.
//  The monitor's reply starts with its own address 0x6E and checksums
//  against the host's virtual address 0x50.
//

import Foundation

enum DDCPacket {
    /// 7-bit I2C address of the DDC/CI endpoint (0x6E/0x6F on the wire).
    static let chipAddress: UInt32 = 0x37
    /// Host source address; passed as IOAVService's "offset" argument.
    static let dataAddress: UInt32 = 0x51
    static let brightnessCode: UInt8 = 0x10
    /// Bytes a Get-VCP reply occupies; read this many and parse.
    static let replyLength = 11

    /// Get VCP Feature request: length 0x82, opcode 0x01, code, checksum.
    static func getVCPRequest(_ code: UInt8) -> [UInt8] {
        withChecksum([0x82, 0x01, code])
    }

    /// Set VCP Feature request: length 0x84, opcode 0x03, code, value hi/lo.
    static func setVCPRequest(_ code: UInt8, value: UInt16) -> [UInt8] {
        withChecksum([0x84, 0x03, code, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    private static func withChecksum(_ body: [UInt8]) -> [UInt8] {
        body + [body.reduce(0x6E ^ 0x51, ^)]
    }

    struct VCPValue: Equatable {
        let current: UInt16
        let maximum: UInt16
    }

    /// Parses a Get-VCP reply: 6E 88 02 rc code type maxH maxL curH curL chk.
    /// Returns nil for anything a monitor without DDC (or an HDMI path that
    /// drops it) tends to return: wrong checksum, non-zero result code, a
    /// different code, a zero maximum, or all-0x00/0xFF noise.
    static func parseVCPReply(_ bytes: [UInt8], expecting code: UInt8) -> VCPValue? {
        guard bytes.count >= replyLength else { return nil }
        let reply = Array(bytes.prefix(replyLength))
        guard reply[0] == 0x6E, reply[1] == 0x88, reply[2] == 0x02,
              reply[3] == 0x00, reply[4] == code else { return nil }
        let expected = reply[0..<(replyLength - 1)].reduce(UInt8(0x50), ^)
        guard reply[replyLength - 1] == expected else { return nil }
        let maximum = UInt16(reply[6]) << 8 | UInt16(reply[7])
        let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
        guard maximum > 0 else { return nil }
        return VCPValue(current: min(current, maximum), maximum: maximum)
    }

    /// Fraction 0…1 to a raw VCP value, rounded, clamped to 0…maximum.
    static func raw(fraction: Double, maximum: UInt16) -> UInt16 {
        guard fraction.isFinite else { return 0 }
        let clamped = min(1, max(0, fraction))
        return UInt16((clamped * Double(maximum)).rounded())
    }

    static func fraction(raw: UInt16, maximum: UInt16) -> Double {
        guard maximum > 0 else { return 0 }
        return min(1, Double(raw) / Double(maximum))
    }
}
