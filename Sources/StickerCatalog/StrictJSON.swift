// SPDX-License-Identifier: Apache-2.0
// JSONDecoder silently keeps the last of two equal keys. Catalogues and pack manifests must not
// hide a second value, so they are scanned for duplicate object keys before decoding.
import Foundation

public enum StickerJSON {
    /// The first duplicate key with its JSON pointer, or `nil`. Assumes otherwise valid JSON; the
    /// decoder reports syntax errors afterwards.
    public static func duplicateKey(in data: Data) -> String? {
        var scanner = Scanner(bytes: [UInt8](data))
        return scanner.value(path: "")
    }

    private struct Scanner {
        let bytes: [UInt8]
        var index = 0

        init(bytes: [UInt8]) { self.bytes = bytes }

        mutating func skipSpace() {
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
        }

        mutating func string() -> String {
            index += 1
            var raw: [UInt8] = []
            while index < bytes.count, bytes[index] != 0x22 {
                if bytes[index] == 0x5C, index + 1 < bytes.count {
                    raw.append(bytes[index])
                    index += 1
                }
                raw.append(bytes[index])
                index += 1
            }
            index += 1
            // Decode escapes so `"a"` and `"\u0061"` count as the same key.
            let quoted = Data([0x22] + raw + [0x22])
            return (try? JSONDecoder().decode(String.self, from: quoted)) ?? String(decoding: raw, as: UTF8.self)
        }

        mutating func value(path: String) -> String? {
            skipSpace()
            guard index < bytes.count else { return nil }
            switch bytes[index] {
            case 0x7B:  // {
                index += 1
                var keys = Set<String>()
                while true {
                    skipSpace()
                    guard index < bytes.count else { return nil }
                    if bytes[index] == 0x7D {
                        index += 1
                        return nil
                    }
                    if bytes[index] == 0x2C {
                        index += 1
                        continue
                    }
                    guard bytes[index] == 0x22 else { return nil }
                    let key = string()
                    let pointer =
                        path + "/"
                        + key.replacingOccurrences(of: "~", with: "~0")
                        .replacingOccurrences(of: "/", with: "~1")
                    if !keys.insert(key).inserted { return pointer }
                    skipSpace()
                    guard index < bytes.count, bytes[index] == 0x3A else { return nil }
                    index += 1
                    if let found = value(path: pointer) { return found }
                }
            case 0x5B:  // [
                index += 1
                var position = 0
                while true {
                    skipSpace()
                    guard index < bytes.count else { return nil }
                    if bytes[index] == 0x5D {
                        index += 1
                        return nil
                    }
                    if bytes[index] == 0x2C {
                        index += 1
                        position += 1
                        continue
                    }
                    if let found = value(path: "\(path)/\(position)") { return found }
                }
            case 0x22:
                _ = string()
                return nil
            default:
                while index < bytes.count, ![0x2C, 0x7D, 0x5D].contains(bytes[index]) { index += 1 }
                return nil
            }
        }
    }
}
