import Foundation
import Combine

final class RelayClient: ObservableObject {
    @Published private(set) var sentCount = 0
    @Published private(set) var failCount = 0
    @Published private(set) var lastLatencyMs: Int?
    @Published private(set) var lastResultText = "尚未发送"
    @Published private(set) var lastSentAt: Date?

    /// 由界面上的「自动转发」开关控制。
    var isEnabled = true

    private var endpoint: URL?
    private var inFlight = false

    func configure(urlText: String) {
        endpoint = HeartLogic.normalizeServerURL(urlText)
        if endpoint == nil {
            lastResultText = "电脑地址格式不正确"
        }
    }

    /// 不依赖手环，直接向电脑发一条 72 BPM，用于验证手机 → 电脑链路。
    func sendTest() {
        guard endpoint != nil else {
            failCount += 1
            lastResultText = "电脑地址格式不正确"
            return
        }
        send(bpm: 72, device: "iOS 测试", force: true)
    }

    func send(bpm: Int, device: String, force: Bool = false) {
        guard force || isEnabled else { return }
        guard !inFlight, let url = endpoint else { return }
        inFlight = true

        let payload = HeartLogic.makePayload(bpm: bpm, device: device)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2.0)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = payload

        let started = Date()
        URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
            let elapsed = max(0, Int(Date().timeIntervalSince(started) * 1000))
            let code = (response as? HTTPURLResponse)?.statusCode
            var success = false
            var text = ""
            if let error = error {
                text = "发送失败：\(error.localizedDescription)"
            } else if let code = code, (200..<300).contains(code) {
                success = true
                text = "HTTP \(code) · \(elapsed) ms"
            } else {
                text = "电脑返回异常状态：\(code.map { String($0) } ?? "无响应")"
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.inFlight = false
                if success {
                    self.sentCount += 1
                    self.lastLatencyMs = elapsed
                    self.lastSentAt = Date()
                    self.lastResultText = text
                } else {
                    self.failCount += 1
                    self.lastResultText = text
                }
            }
        }.resume()
    }
}
