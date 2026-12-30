import Foundation
import CommonCrypto

/// 密文源 / 密钥测试。脚本可用 sign + data 的方式下发加密列表。
enum PXCrypto {
    static func keyData(from passphrase: String) -> Data {
        let input = Data(passphrase.utf8)
        var digest = Data(count: Int(CC_SHA256_DIGEST_LENGTH))
        digest.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            input.withUnsafeBytes { raw in
                _ = CC_SHA256(raw.baseAddress, CC_LONG(input.count), base.assumingMemoryBound(to: UInt8.self))
            }
        }
        return digest
    }

    private static func aes(_ data: Data, key: Data, iv: Data, encrypt: Bool) -> Data? {
        let outputLength = data.count + kCCBlockSizeAES128
        var output = Data(count: outputLength)
        var moved: size_t = 0

        let status = data.withUnsafeBytes { (inBuf: UnsafeRawBufferPointer) -> CCCryptorStatus in
            key.withUnsafeBytes { (keyBuf: UnsafeRawBufferPointer) -> CCCryptorStatus in
                iv.withUnsafeBytes { (ivBuf: UnsafeRawBufferPointer) -> CCCryptorStatus in
                    output.withUnsafeMutableBytes { (outBuf: UnsafeMutableRawBufferPointer) -> CCCryptorStatus in
                        CCCrypt(encrypt ? CCOperation(kCCEncrypt) : CCOperation(kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyBuf.baseAddress, key.count,
                                ivBuf.baseAddress,
                                inBuf.baseAddress, data.count,
                                outBuf.baseAddress, outputLength,
                                &moved)
                    }
                }
            }
        }

        guard status == kCCSuccess else { return nil }
        output.removeSubrange(moved..<output.count)
        return output
    }

    /// 输出格式：hex(iv) + ":" + hex(cipher)
    static func encrypt(_ plain: String, passphrase: String) -> String? {
        guard !passphrase.isEmpty, let data = plain.data(using: .utf8) else { return nil }
        var iv = Data(count: kCCBlockSizeAES128)
        let result = iv.withUnsafeMutableBytes { buffer -> Int32 in
            guard let base = buffer.baseAddress else { return -1 }
            return SecRandomCopyBytes(kSecRandomDefault, kCCBlockSizeAES128, base)
        }
        guard result == 0 else { return nil }
        guard let cipher = aes(data, key: keyData(from: passphrase), iv: iv, encrypt: true) else { return nil }
        return iv.pxHex + ":" + cipher.pxHex
    }

    static func decrypt(_ payload: String, passphrase: String) -> String? {
        guard !passphrase.isEmpty else { return nil }
        let parts = payload.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let iv = Data(pxHex: parts[0]),
              let cipher = Data(pxHex: parts[1]),
              iv.count == kCCBlockSizeAES128 else { return nil }
        guard let plain = aes(cipher, key: keyData(from: passphrase), iv: iv, encrypt: false) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    static func hmac(_ text: String, secret: String) -> String {
        let key = Data(secret.utf8)
        let message = Data(text.utf8)
        var digest = Data(count: Int(CC_SHA256_DIGEST_LENGTH))
        digest.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            message.withUnsafeBytes { msgPtr in
                key.withUnsafeBytes { keyPtr in
                    CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256), keyPtr.baseAddress, key.count,
                           msgPtr.baseAddress, message.count,
                           base)
                }
            }
        }
        return digest.pxHex
    }

    /// 生成一个可直接填进脚本 sign 字段的动态密钥。
    static func generateSignKey() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<24).compactMap { _ in alphabet.randomElement() })
    }
}

/// 分享链接载荷：iplayer2://import?payload=base64(json)
enum PXSharePayload {
    struct Item: Codable {
        var name: String
        var address: String
        var image: String
        var plat: String
    }

    static func encode(_ items: [Item]) -> String? {
        guard !items.isEmpty, let data = try? JSONEncoder().encode(items) else { return nil }
        return data.base64EncodedString()
    }

    static func decode(_ payload: String) -> [Item] {
        guard let data = Data(base64Encoded: payload),
              let items = try? JSONDecoder().decode([Item].self, from: data) else { return [] }
        return items
    }

    static func importPayload(_ payload: String) {
        let items = decode(payload)
        guard !items.isEmpty else {
            PXHUDCenter.shared.show(.error, "载荷解析失败")
            return
        }
        var added = 0
        for item in items where PXConfig.isPlayable(item.address) {
            PXLibraryStore.shared.addRemoteLink(name: item.name.isEmpty ? item.address : item.name, address: item.address)
            added += 1
        }
        PXHUDCenter.shared.show(.success, "已导入 \(added) 条")
    }
}
