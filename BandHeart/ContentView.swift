import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var manager = HeartRateManager()
    @StateObject private var relay = RelayClient()

    @AppStorage("serverURL") private var serverURL = "http://192.168.1.23:18181/hr"
    @AppStorage("relayEnabled") private var relayEnabled = true
    @AppStorage("keepAwake") private var keepAwake = true

    @State private var showLog = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    header
                    heartRateCard
                    relayCard
                    deviceCard
                    settingsCard
                    logCard
                    footer
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            relay.configure(urlText: serverURL)
            relay.isEnabled = relayEnabled
            manager.onHeartRate = { sample in
                relay.send(bpm: sample.bpm, device: manager.connectedDeviceName ?? "")
            }
            UIApplication.shared.isIdleTimerDisabled = keepAwake
            manager.startScan()
        }
        .onChange(of: serverURL) { value in
            relay.configure(urlText: value)
        }
        .onChange(of: relayEnabled) { value in
            relay.isEnabled = value
        }
        .onChange(of: keepAwake) { value in
            UIApplication.shared.isIdleTimerDisabled = value
        }
        .onChange(of: manager.latest?.bpm) { _ in
            triggerPulse()
        }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.pink)
            VStack(alignment: .leading, spacing: 2) {
                Text("心火")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("小米手环 11 → 电脑置顶小窗")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            statusPill
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private var statusPill: some View {
        let info = pillInfo
        return HStack(spacing: 5) {
            Circle().fill(info.color).frame(width: 7, height: 7)
            Text(info.text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(info.color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(info.color.opacity(0.13)))
    }

    private var pillInfo: (text: String, color: Color) {
        if manager.isConnected {
            return (manager.latest != nil ? "接收中" : "已连接", .green)
        }
        switch manager.bluetoothState {
        case .poweredOn: return ("未连接", .orange)
        case .poweredOff: return ("蓝牙已关", .red)
        case .unauthorized: return ("未授权", .red)
        case .unsupported: return ("不支持", .red)
        default: return ("准备中", .gray)
        }
    }

    // MARK: - 心率卡片

    private var heartRateCard: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.pink.opacity(0.10))
                    .frame(width: 150, height: 150)
                Image(systemName: "heart.fill")
                    .font(.system(size: 108))
                    .foregroundColor(heartColor)
                    .scaleEffect(pulse ? 1.07 : 1.0)
                    .shadow(color: Color.pink.opacity(0.28), radius: 14, x: 0, y: 7)
                Text(bpmText)
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.5)
                    .offset(y: 4)
            }
            .padding(.top, 8)

            HStack(spacing: 6) {
                Text("BPM")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.secondary)
                if manager.latest?.sensorContact == true {
                    Text("· 佩戴中")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if let rr = manager.latest?.rrIntervalsMs.last {
                    Text(String(format: "· RR %.0f ms", rr))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Text(manager.statusText)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            if let name = manager.connectedDeviceName, !name.isEmpty {
                HStack(spacing: 12) {
                    Label(name, systemImage: "sensor.tag.radiowaves.forward")
                        .lineLimit(1)
                    if let battery = manager.battery {
                        Label("\(battery)%", systemImage: batterySymbol(battery))
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 14)
        .background(cardBackground)
    }

    private var heartColor: Color {
        manager.latest == nil
            ? Color(.systemGray3)
            : Color(red: 1.0, green: 0.23, blue: 0.36)
    }

    private var bpmText: String {
        if let latest = manager.latest { return "\(latest.bpm)" }
        return "--"
    }

    private func batterySymbol(_ level: Int) -> String {
        if level > 70 { return "battery.100" }
        if level > 40 { return "battery.75" }
        if level > 15 { return "battery.50" }
        return "battery.25"
    }

    // MARK: - 转发卡片

    private var relayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("发送到电脑", systemImage: "paperplane.fill")
                    .font(.headline)
                Spacer()
                Toggle("", isOn: $relayEnabled)
                    .labelsHidden()
                    .tint(.pink)
            }

            HStack(spacing: 8) {
                TextField("http://192.168.1.23:18181/hr", text: $serverURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.URL)
                    .font(.system(.footnote, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                    )
                Button("发送测试") {
                    relay.sendTest()
                }
                .buttonStyle(.bordered)
                .tint(.pink)
                .font(.footnote.weight(.semibold))
            }

            HStack(spacing: 18) {
                statItem(title: "成功", value: "\(relay.sentCount)")
                statItem(title: "失败", value: "\(relay.failCount)")
                statItem(title: "延迟", value: relay.lastLatencyMs.map { "\($0) ms" } ?? "--")
                Spacer()
            }

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: relay.failCount > 0 && relay.sentCount == 0
                      ? "exclamationmark.triangle.fill"
                      : "checkmark.circle.fill")
                    .foregroundColor(relay.failCount > 0 && relay.sentCount == 0 ? .orange : .green)
                Text(relay.lastResultText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            Text("手机和电脑要在同一个路由器下。电脑 IP 变了就改这里，并在电脑端「网络模式设置…」里核对。")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(cardBackground)
    }

    private func statItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
        }
    }

    // MARK: - 设备卡片

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("附近设备", systemImage: "dot.radiowaves.left.and.right")
                    .font(.headline)
                Spacer()
                if manager.isConnected {
                    Button("断开") {
                        manager.disconnect()
                    }
                    .font(.footnote.weight(.semibold))
                    .tint(.red)
                } else if manager.isScanning {
                    Button("停止扫描") {
                        manager.stopScan()
                    }
                    .font(.footnote)
                    .tint(.secondary)
                } else {
                    Button("重新扫描") {
                        manager.startScan()
                    }
                    .font(.footnote.weight(.semibold))
                    .tint(.pink)
                }
            }

            if let name = manager.connectedDeviceName, manager.isConnected {
                HStack(spacing: 8) {
                    Image(systemName: "heart.circle.fill")
                        .foregroundColor(.pink)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("已连接 · 需要切换设备时先点「断开」")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.pink.opacity(0.10))
                )
            }

            if manager.devices.isEmpty {
                Text(scanHint)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(manager.devices) { device in
                        deviceRow(device)
                        if device.id != manager.devices.last?.id {
                            Divider()
                        }
                    }
                }
            }

            Text("先在手机手环上开启「心率广播 / Share HR」，并退出「小米运动健康」，避免它占用蓝牙连接。")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(cardBackground)
    }

    private var scanHint: String {
        switch manager.bluetoothState {
        case .poweredOff:
            return "蓝牙已关闭，请在系统设置中打开蓝牙。"
        case .unauthorized:
            return "未授权蓝牙，请在「设置 → 隐私与安全性 → 蓝牙」中允许本应用。"
        case .unsupported:
            return "此设备不支持低功耗蓝牙。"
        case .poweredOn:
            return manager.isScanning
                ? "正在扫描，请确保手环已开启心率广播并靠近手机…"
                : "还没有发现设备，点「重新扫描」再试一次。"
        default:
            return "正在等待蓝牙就绪…"
        }
    }

    private func deviceRow(_ device: DiscoveredDevice) -> some View {
        Button {
            manager.connect(device)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: device.supportsHeartRate ? "heart.fill" : "dot.radiowaves.left.and.right")
                    .foregroundColor(device.supportsHeartRate ? .pink : .secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(device.supportsHeartRate
                         ? "支持标准心率服务 0x180D · \(device.signalText)"
                         : device.signalText)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text("连接")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.pink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.pink.opacity(0.12)))
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(manager.isConnected)
        .opacity(manager.isConnected ? 0.45 : 1.0)
    }

    // MARK: - 设置 / 日志

    private var settingsCard: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $keepAwake) {
                Label("保持屏幕常亮", systemImage: "sun.max.fill")
                    .font(.subheadline)
            }
            .tint(.pink)
            .padding(.vertical, 10)
            Divider()
            HStack {
                Label("上次心率时间", systemImage: "clock")
                    .font(.subheadline)
                Spacer()
                Text(lastBeatText)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 10)
        }
        .padding(.horizontal, 14)
        .background(cardBackground)
    }

    private var lastBeatText: String {
        guard let date = manager.lastBeatAt else { return "暂无" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showLog.toggle()
                }
            } label: {
                HStack {
                    Label("运行日志（\(manager.logLines.count)）", systemImage: "text.alignleft")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: showLog ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showLog {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(manager.logLines.indices, id: \.self) { index in
                            Text(manager.logLines[index])
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 190)
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var footer: some View {
        Text("心率数据只在本机与局域网内传输，不联网、不上传。广播约 1 次/秒，仅供个人参考，不能用于医疗诊断。")
            .font(.caption2)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 3)
    }

    // MARK: - 动画

    private func triggerPulse() {
        withAnimation(.easeOut(duration: 0.12)) {
            pulse = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.easeInOut(duration: 0.22)) {
                pulse = false
            }
        }
    }
}
