import Foundation
import Combine
import CoreBluetooth

struct DiscoveredDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
    let supportsHeartRate: Bool

    var signalText: String {
        let level: String
        switch rssi {
        case (-55)...: level = "信号强"
        case (-72)..<(-55): level = "信号中"
        default: level = "信号弱"
        }
        return "\(level) \(rssi) dBm"
    }
}

/// 负责手机端 BLE：扫描附近的 0x180D 心率广播设备、连接、订阅 0x2A37 通知。
final class HeartRateManager: NSObject, ObservableObject {

    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var isScanning = false
    @Published private(set) var devices: [DiscoveredDevice] = []
    @Published private(set) var connectedDeviceName: String?
    @Published private(set) var isConnected = false
    @Published private(set) var latest: HeartRateSample?
    @Published private(set) var lastBeatAt: Date?
    @Published private(set) var battery: Int?
    @Published private(set) var statusText = "正在准备蓝牙…"
    @Published private(set) var logLines: [String] = []

    /// 每收到一帧有效心率回调一次（主线程）。
    var onHeartRate: ((HeartRateSample) -> Void)?

    private(set) var connectedID: UUID?

    private var central: CBCentralManager!
    private var knownPeripherals: [UUID: CBPeripheral] = [:]
    private var advInfo: [UUID: (name: String, rssi: Int, supportsHR: Bool)] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var userRequestedDisconnect = false
    private var reconnectWorkItem: DispatchWorkItem?
    private let lastDeviceKey = "lastPeripheralUUID"

    override init() {
        super.init()
        central = CBCentralManager(
            delegate: self,
            queue: .main,
            options: [CBCentralManagerOptionShowPowerAlertKey: true]
        )
    }

    // MARK: - 扫描

    func startScan() {
        guard central.state == .poweredOn else {
            statusText = HeartRateManager.stateDescription(central.state)
            return
        }
        reconnectWorkItem?.cancel()
        central.stopScan()
        devices = []
        knownPeripherals.removeAll()
        advInfo.removeAll()
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        isScanning = true
        if !isConnected { statusText = "正在扫描附近的心率设备…" }
        log("开始扫描")
    }

    func stopScan() {
        guard isScanning else { return }
        central.stopScan()
        isScanning = false
        if !isConnected { statusText = "扫描已停止" }
        log("停止扫描")
    }

    // MARK: - 连接

    func connect(_ device: DiscoveredDevice) {
        guard let peripheral = knownPeripherals[device.id] else { return }
        userRequestedDisconnect = false
        reconnectWorkItem?.cancel()
        central.stopScan()
        isScanning = false
        connectedPeripheral = peripheral
        connectedID = device.id
        connectedDeviceName = device.name
        peripheral.delegate = self
        statusText = "正在连接 \(device.name)…"
        log("连接 \(device.name)")
        central.connect(peripheral, options: nil)
    }

    /// App 启动或蓝牙刚就绪时，尝试重连上一次成功连接过的设备。
    func connectLastDeviceIfPossible() {
        guard central.state == .poweredOn, connectedPeripheral == nil else { return }
        guard let text = UserDefaults.standard.string(forKey: lastDeviceKey),
              let id = UUID(uuidString: text) else { return }
        guard let peripheral = central.retrievePeripherals(withIdentifiers: [id]).first else { return }

        userRequestedDisconnect = false
        connectedPeripheral = peripheral
        connectedID = peripheral.identifier
        connectedDeviceName = peripheral.name ?? "上次的心率设备"
        peripheral.delegate = self
        statusText = "正在重连 \(connectedDeviceName ?? "上次的设备")…"
        log("自动重连上次设备")
        central.connect(peripheral, options: nil)
    }

    func disconnect() {
        userRequestedDisconnect = true
        reconnectWorkItem?.cancel()
        if let peripheral = connectedPeripheral {
            central.cancelPeripheralConnection(peripheral)
        }
        connectedPeripheral = nil
        connectedID = nil
        isConnected = false
        connectedDeviceName = nil
        latest = nil
        lastBeatAt = nil
        battery = nil
        statusText = "已断开"
        log("主动断开")
    }

    private func scheduleReconnect() {
        guard !userRequestedDisconnect, let id = connectedID, central.state == .poweredOn else { return }
        reconnectWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            guard !self.userRequestedDisconnect, !self.isConnected else { return }
            let peripheral = self.connectedPeripheral
                ?? self.central.retrievePeripherals(withIdentifiers: [id]).first
            guard let target = peripheral else {
                self.statusText = "连接已断开，请重新扫描连接"
                return
            }
            self.connectedPeripheral = target
            target.delegate = self
            self.central.connect(target, options: nil)
            self.statusText = "连接中断，正在重连…"
            self.log("尝试自动重连")
        }
        reconnectWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: item)
    }

    // MARK: - 工具

    private func rebuildDevices() {
        let list = advInfo.map { id, info in
            DiscoveredDevice(
                id: id,
                name: info.name,
                rssi: info.rssi,
                supportsHeartRate: info.supportsHR
            )
        }
        devices = Array(
            list.sorted { a, b in
                if a.supportsHeartRate != b.supportsHeartRate { return a.supportsHeartRate }
                return a.rssi > b.rssi
            }.prefix(40)
        )
    }

    private func log(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let line = "\(formatter.string(from: Date())) \(message)"
        if logLines.count >= 120 {
            logLines.removeFirst(logLines.count - 119)
        }
        logLines.append(line)
        print("[XinHuo] \(line)")
    }

    static func stateDescription(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn: return "蓝牙已就绪"
        case .poweredOff: return "蓝牙已关闭，请在系统设置中打开"
        case .unauthorized: return "未授权使用蓝牙，请在系统设置中允许"
        case .unsupported: return "此设备不支持低功耗蓝牙"
        case .resetting: return "蓝牙正在重置…"
        case .unknown: return "正在准备蓝牙…"
        @unknown default: return "蓝牙状态未知"
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension HeartRateManager: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
        switch central.state {
        case .poweredOn:
            log("蓝牙已开启")
            if connectedPeripheral == nil {
                connectLastDeviceIfPossible()
            }
            if connectedPeripheral == nil && !isScanning {
                startScan()
            } else if connectedPeripheral == nil {
                statusText = "正在扫描附近的心率设备…"
            }
        case .poweredOff:
            statusText = "蓝牙已关闭，请在系统设置中打开"
            isScanning = false
            isConnected = false
            log("蓝牙关闭")
        case .unauthorized:
            statusText = "未授权使用蓝牙，请在系统设置中允许"
            log("蓝牙未授权")
        case .unsupported:
            statusText = "此设备不支持低功耗蓝牙"
            log("设备不支持 BLE")
        case .resetting:
            statusText = "蓝牙正在重置…"
        case .unknown:
            statusText = "正在准备蓝牙…"
        @unknown default:
            statusText = "蓝牙状态未知"
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        if connectedID == peripheral.identifier { return }
        let rssiValue = RSSI.intValue
        guard rssiValue != 127 else { return }

        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (peripheral.name ?? advName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let supportsHR = services.contains(CBUUID(string: HeartLogic.heartRateServiceUUID))
        guard supportsHR || !name.isEmpty else { return }

        // 允许重复上报是为了拿到后续 scan response 里的设备名；列表只在新增 / 名字变化 / 心率标记变化时重建，避免界面抖动。
        let id = peripheral.identifier
        let isNew = advInfo[id] == nil
        let oldName = advInfo[id]?.name
        let oldSupportsHR = advInfo[id]?.supportsHR
        let displayName = name.isEmpty ? "未命名设备" : name

        knownPeripherals[id] = peripheral
        advInfo[id] = (name: displayName, rssi: rssiValue, supportsHR: supportsHR)
        if isNew || oldSupportsHR != supportsHR || (oldName == "未命名设备" && displayName != "未命名设备") {
            rebuildDevices()
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        isConnected = true
        connectedPeripheral = peripheral
        connectedID = peripheral.identifier
        if let name = peripheral.name, !name.isEmpty {
            connectedDeviceName = name
        }
        latest = nil
        lastBeatAt = nil
        battery = nil
        statusText = "已连接，正在订阅心率…"
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: lastDeviceKey)
        log("已连接 \(connectedDeviceName ?? "")，发现服务")
        peripheral.discoverServices([
            CBUUID(string: HeartLogic.heartRateServiceUUID),
            CBUUID(string: HeartLogic.batteryServiceUUID)
        ])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        statusText = "连接失败：\(error?.localizedDescription ?? "未知原因")"
        log("连接失败 \(error?.localizedDescription ?? "")")
        scheduleReconnect()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        lastBeatAt = nil
        if userRequestedDisconnect {
            statusText = "已断开"
        } else {
            statusText = "连接中断，3 秒后自动重连…"
            log("连接中断 \(error?.localizedDescription ?? "")")
            scheduleReconnect()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension HeartRateManager: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log("发现服务失败：\(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services else { return }
        for service in services {
            if service.uuid == CBUUID(string: HeartLogic.heartRateServiceUUID) {
                peripheral.discoverCharacteristics(
                    [CBUUID(string: HeartLogic.heartRateMeasurementUUID)],
                    for: service
                )
            } else if service.uuid == CBUUID(string: HeartLogic.batteryServiceUUID) {
                peripheral.discoverCharacteristics(
                    [CBUUID(string: HeartLogic.batteryLevelUUID)],
                    for: service
                )
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log("发现特征失败：\(error.localizedDescription)")
            return
        }
        guard let characteristics = service.characteristics else { return }
        for characteristic in characteristics {
            if characteristic.uuid == CBUUID(string: HeartLogic.heartRateMeasurementUUID) {
                peripheral.setNotifyValue(true, for: characteristic)
                log("已订阅 0x2A37，等待手环广播")
            } else if characteristic.uuid == CBUUID(string: HeartLogic.batteryLevelUUID) {
                peripheral.readValue(for: characteristic)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            statusText = "订阅心率失败：\(error.localizedDescription)"
            log("订阅失败：\(error.localizedDescription)")
            return
        }
        if characteristic.uuid == CBUUID(string: HeartLogic.heartRateMeasurementUUID), characteristic.isNotifying {
            statusText = "等待心率数据…（确认手环已开启心率广播）"
            log("心率通知已开启")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        if characteristic.uuid == CBUUID(string: HeartLogic.heartRateMeasurementUUID) {
            guard let sample = HeartLogic.parseHeartRateMeasurement(data) else { return }
            latest = sample
            lastBeatAt = Date()
            statusText = "正在接收实时心率"
            onHeartRate?(sample)
        } else if characteristic.uuid == CBUUID(string: HeartLogic.batteryLevelUUID) {
            battery = data.first.map { Int($0) }
        }
    }
}
