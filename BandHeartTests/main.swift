// pure-Swift logic tests：在 macOS / Linux 上用 swiftc 直接编译运行，不依赖模拟器。
import Foundation

var failures = 0

func check(_ condition: Bool, _ name: String) {
    if condition {
        print("PASS  \(name)")
    } else {
        print("FAIL  \(name)")
        failures += 1
    }
}

func checkEqual<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    if got == want {
        print("PASS  \(name)")
    } else {
        print("FAIL  \(name): got \(got), want \(want)")
        failures += 1
    }
}

// MARK: 0x2A37 解析

// 8 位心率 + 支持接触检测且接触
let s1 = HeartLogic.parseHeartRateMeasurement(Data([0x06, 72]))
checkEqual(s1?.bpm, 72, "8-bit bpm 72")
checkEqual(s1?.sensorContact, true, "sensor contact true")
checkEqual(s1?.rrIntervalsMs ?? [], [], "no RR when flag not set")

// 接触位 = 2（支持但未接触）
let s2 = HeartLogic.parseHeartRateMeasurement(Data([0x04, 65]))
checkEqual(s2?.bpm, 65, "8-bit bpm 65")
checkEqual(s2?.sensorContact, false, "sensor contact false")

// 不支持接触检测
let s3 = HeartLogic.parseHeartRateMeasurement(Data([0x00, 20]))
checkEqual(s3?.bpm, 20, "lower bound 20 accepted")
checkEqual(s3?.sensorContact, nil, "sensor contact nil")

let s3b = HeartLogic.parseHeartRateMeasurement(Data([0x00, 250]))
checkEqual(s3b?.bpm, 250, "upper bound 250 accepted")

// 16 位心率（小端）
let s4 = HeartLogic.parseHeartRateMeasurement(Data([0x01, 0xB4, 0x00]))
checkEqual(s4?.bpm, 180, "16-bit bpm 180 little endian")

let s5 = HeartLogic.parseHeartRateMeasurement(Data([0x07, 0x2C, 0x01]))
check(s5 == nil, "16-bit out-of-range (300) returns nil")

// 能量消耗字段 + RR 间期
// flags = 0x1E (0x10 RR | 0x08 energy | 0x06 contact)
// bpm 80, energy 2 bytes, RR raw 0x0400 (=1000 ms), 0x0200 (=500 ms), 末尾 1 字节残片忽略
let rrPacket = Data([0x1E, 80, 0x10, 0x27, 0x00, 0x04, 0x00, 0x02, 0x7F])
let s6 = HeartLogic.parseHeartRateMeasurement(rrPacket)
checkEqual(s6?.bpm, 80, "bpm with energy + RR")
checkEqual(s6?.rrIntervalsMs.count, 2, "two complete RR intervals")
check(abs((s6?.rrIntervalsMs[0] ?? 0) - 1000.0) < 0.001, "RR 1024 raw -> 1000 ms")
check(abs((s6?.rrIntervalsMs[1] ?? 0) - 500.0) < 0.001, "RR 512 raw -> 500 ms")

// 16 位 + 能量消耗（无 RR）: flags = 0x09 | 0x06 = 0x0F
let s7 = HeartLogic.parseHeartRateMeasurement(Data([0x0F, 0x64, 0x00, 0x01, 0x02]))
checkEqual(s7?.bpm, 100, "16-bit bpm with energy offset skipped")

// 截断 / 空数据
check(HeartLogic.parseHeartRateMeasurement(Data()) == nil, "empty data -> nil")
check(HeartLogic.parseHeartRateMeasurement(Data([0x06])) == nil, "missing bpm byte -> nil")
check(HeartLogic.parseHeartRateMeasurement(Data([0x01, 0x50])) == nil, "truncated 16-bit -> nil")

// 明显不合理的值
check(HeartLogic.parseHeartRateMeasurement(Data([0x06, 0])) == nil, "bpm 0 rejected")
check(HeartLogic.parseHeartRateMeasurement(Data([0x06, 19])) == nil, "bpm 19 rejected")
check(HeartLogic.parseHeartRateMeasurement(Data([0x06, 251])) == nil, "bpm 251 rejected")

// MARK: 发往电脑端的 JSON

let payloadData = HeartLogic.makePayload(bpm: 77, device: "Xiaomi Smart Band 11 ADF6", timestampMs: 1766000000123)
let payloadObject = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any]
checkEqual(payloadObject?["bpm"] as? Int, 77, "payload bpm")
checkEqual(payloadObject?["ts"] as? Int64, 1766000000123, "payload ts")
checkEqual(payloadObject?["device"] as? String, "Xiaomi Smart Band 11 ADF6", "payload device")
checkEqual(payloadObject?["source"] as? String, "XinHuo-iOS", "payload source")

let payloadNoDevice = (try? JSONSerialization.jsonObject(with: HeartLogic.makePayload(bpm: 66, device: "   "))) as? [String: Any]
check(payloadNoDevice?["device"] == nil, "blank device omitted")
checkEqual(payloadNoDevice?["bpm"] as? Int, 66, "payload bpm without device")

// MARK: 地址规范化

func normalized(_ raw: String) -> String? {
    HeartLogic.normalizeServerURL(raw)?.absoluteString
}

checkEqual(normalized("http://192.168.1.23:18181/hr"), "http://192.168.1.23:18181/hr", "full URL unchanged")
checkEqual(normalized("  http://192.168.1.23:18181/hr  "), "http://192.168.1.23:18181/hr", "trim spaces")
checkEqual(normalized("http://192.168.1.23:18181"), "http://192.168.1.23:18181/hr", "append /hr to bare host")
checkEqual(normalized("http://192.168.1.23:18181/"), "http://192.168.1.23:18181/hr", "append /hr to root path")
checkEqual(normalized("192.168.1.23:18181"), "http://192.168.1.23:18181/hr", "add http scheme")
checkEqual(normalized("192.168.1.23:18181/hr"), "http://192.168.1.23:18181/hr", "add scheme and keep path")
checkEqual(normalized("https://example.com/heart"), "https://example.com/heart", "https custom path kept")
check(normalized("") == nil, "empty URL -> nil")
check(normalized("ftp://192.168.1.23/hr") == nil, "non-http scheme rejected")
check(normalized("http://") == nil, "missing host rejected")
check(normalized("hello world") == nil, "invalid host rejected")

print("")
if failures == 0 {
    print("ALL LOGIC TESTS PASSED")
} else {
    print("\(failures) TEST(S) FAILED")
    exit(1)
}
