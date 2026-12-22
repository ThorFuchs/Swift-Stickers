// SPDX-License-Identifier: Apache-2.0
import CZlib

public enum LegacyZlib {
    /// A checksum through this package's own bridge, so the module is really used and linked.
    public static func crc32(_ bytes: [UInt8]) -> UInt32 { UInt32(CZlib.crc32(0, bytes, uInt(bytes.count))) }
}
