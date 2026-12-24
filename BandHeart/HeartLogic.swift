import Foundation

/// 一条标准 BLE 心率测量（0x2A37）解析结果。
struct HeartRateSample: Equatable {
    let bpm: Int
    /// nil = 设备未提供接触检测；true = 正在接触皮肤；false = 未接触。
    let sensorContact: Bool?
    /// RR 间期（毫秒），仅在 flags 的 RR 位为 1 时非空。
    let rrIntervalsMs: [Double]
}

/// 纯逻辑层：不依赖 UIKit / CoreBluetooth，可在 macOS / Linux 上直接跑测试。
enum HeartLogic {

    // MARK: 标准 BLE GATT UUID

    static let heartRateServiceUUID = "180D"
    static let heartRateMeasurementUUID = "2A37"
    static let batteryServiceUUID = "180F"
    static let batteryLevelUUID = "2A19"

    // MARK: 心率测量解析（Bluetooth SIG Heart Rate Measurement, 0x2A37）

    /// 字节结构：
    ///   byte0        flags
    ///                bit0     = 1 -> 心率值 16 位（小端），0 -> 8 位
    ///                bit1..2  = 接触检测（3=支持且接触，2=支持且未接触，0/1=不支持）
    ///                bit3     = 1 -> 存在 2 字节能量消耗字段
    ///                bit4     = 1 -> 末尾附带若干 2 字节 RR 间期（单位 1/1024 秒）
    ///   byte1...     心率值
    static func parseHeartRateMeasurement(_ data: Data) -> HeartRateSample? {
        let bytes = [UInt8](data)
        guard let flags = bytes.first else { return nil }

        let is16Bit = (flags & 0x01) != 0
        let contactBits = (flags >> 1) & 0x03
        let sensorContact: Bool?
        switch contactBits {
        case 3: sensorContact = true
        case 2: sensorContact = false
        default: sensorContact = nil
        }
        let hasEnergy = (flags & 0x08) != 0
        let hasRR = (flags & 0x10) != 0

        var index = 1
        let bpm: Int
        if is16Bit {
            guard index + 1 < bytes.count else { return nil }
            bpm = Int(bytes[index]) | (Int(bytes[index + 1]) << 8)
            index += 2
        } else {
            guard index < bytes.count else { return nil }
            bpm = Int(bytes[index])
            index += 1
        }

        if hasEnergy { index += 2 }

        var rr: [Double] = []
        if hasRR {
            while index + 1 < bytes.count {
                let raw = Int(bytes[index]) | (Int(bytes[index + 1]) << 8)
                rr.append(Double(raw) / 1024.0 * 1000.0)
                index += 2
            }
        }

        guard (20...250).contains(bpm) else { return nil }
        return HeartRateSample(bpm: bpm, sensorContact: sensorContact, rrIntervalsMs: rr)
    }

    // MARK: 发往电脑端 Band11Heart 的 JSON

    /// 电脑端 `extract_bpm` 识别 `bpm` 字段；附加 ts / device / source 方便以后做历史与多设备。
    static func makePayload(bpm: Int, device: String = "", timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Data {
        var object: [String: Any] = [
            "bpm": bpm,
            "ts": timestampMs,
            "source": "XinHuo-iOS"
        ]
        let name = device.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { object["device"] = name }
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    // MARK: 电脑地址规范化

    /// 允许用户只填 `192.168.1.23:18181` 或 `http://192.168.1.23:18181`，自动补全 scheme 与 `/hr`。
    static func normalizeServerURL(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var components = URLComponents(string: text) else { return nil }
        guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        guard let host = components.host, !host.isEmpty else { return nil }
        if components.path.isEmpty || components.path == "/" {
            components.path = "/hr"
        }
        return components.url
    }
}
