#if DEBUG
import CoreBluetooth
import SwiftUI

/// Debug-only probe for an H59 band. It only reads (battery, stored sleep) and shows the raw replies.
/// Protocol facts: github.com/guidojacoo/bandinha, docs/BLE_PROTOCOL.md (not yet verified on this band).
@Observable
final class BandProbe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let uart = CBUUID(string: "6E40FFF0-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let uartWrite = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let uartNotify = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let bulk = CBUUID(string: "DE5BF728-D711-4E47-AF26-65E3012A5DC7")
    private static let bulkWrite = CBUUID(string: "DE5BF72A-D711-4E47-AF26-65E3012A5DC7")
    private static let bulkNotify = CBUUID(string: "DE5BF729-D711-4E47-AF26-65E3012A5DC7")

    private(set) var log: [String] = []
    private(set) var writable: Set<CBUUID> = []
    var canReadBattery: Bool { writable.contains(Self.uartWrite) }
    var canReadSleep: Bool { writable.contains(Self.bulkWrite) }

    private var central: CBCentralManager?
    private var band: CBPeripheral?
    private var characteristics: [CBUUID: CBCharacteristic] = [:]

    func start() {
        stop()
        log = []
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func stop() {
        central?.stopScan()
        if let band { central?.cancelPeripheralConnection(band) }
        band = nil
        characteristics = [:]
        writable = []
    }

    func readBattery() {
        var frame = [UInt8](repeating: 0, count: 16)
        frame[0] = 0x03
        frame[15] = 0x03 // checksum: sum of the first 15 bytes
        send(frame, to: Self.uartWrite)
    }

    func readSleep() {
        let body: [UInt8] = [0xFF, 0x01]
        let crc = Self.crc16(body)
        send([0xBC, 0x27, UInt8(body.count), 0, UInt8(crc & 0xFF), UInt8(crc >> 8)] + body, to: Self.bulkWrite)
    }

    private static func crc16(_ bytes: [UInt8]) -> UInt16 {
        bytes.reduce(0xFFFF) { crc, byte in
            (0..<8).reduce(crc ^ UInt16(byte)) { c, _ in c & 1 == 1 ? (c >> 1) ^ 0xA001 : c >> 1 }
        }
    }

    private func send(_ bytes: [UInt8], to id: CBUUID) {
        guard let band, let target = characteristics[id] else { return }
        log.append("→ " + hex(bytes))
        let type: CBCharacteristicWriteType = target.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        band.writeValue(Data(bytes), for: target, type: type)
    }

    private func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    private func connect(_ peripheral: CBPeripheral) {
        central?.stopScan()
        band = peripheral
        peripheral.delegate = self
        log.append("Connecting to \(peripheral.name ?? "H59")…")
        central?.connect(peripheral)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            log.append(central.state == .unauthorized ? "Allow Bluetooth for Vita in Settings." : "Bluetooth isn't ready.")
            return
        }
        // A band the iPhone is already connected to doesn't show up in a scan, so ask iOS for it first.
        let known = [Self.uart, Self.bulk] + ["180A", "180D", "180F", "1812"].map { CBUUID(string: $0) }
        if let connected = central.retrieveConnectedPeripherals(withServices: known)
            .first(where: { $0.name?.hasPrefix("H59") == true }) {
            log.append("Found it among connected devices.")
            connect(connected)
        } else {
            log.append("Scanning for H59…")
            central.scanForPeripherals(withServices: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        if band == nil, name?.hasPrefix("H59") == true { connect(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log.append("Connected.")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log.append("Couldn't connect: \(error?.localizedDescription ?? "unknown error")")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == band else { return }
        writable = []
        log.append("Disconnected. \(error?.localizedDescription ?? "")")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        log.append("Service \(service.uuid.uuidString)")
        for c in service.characteristics ?? [] {
            log.append("  \(c.uuid.uuidString)")
            characteristics[c.uuid] = c
            if c.uuid == Self.uartNotify || c.uuid == Self.bulkNotify { peripheral.setNotifyValue(true, for: c) }
        }
    }

    /// A command can be sent once we're listening for its reply.
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard error == nil, c.isNotifying else { return }
        writable.insert(c.uuid == Self.uartNotify ? Self.uartWrite : Self.bulkWrite)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let data = c.value else { return }
        let bytes = [UInt8](data)
        log.append("← " + hex(bytes))
        if c.uuid == Self.uartNotify, bytes.count >= 3, bytes[0] == 0x03 {
            log.append("Battery: \(bytes[1])%\(bytes[2] == 1 ? ", charging" : "")")
        }
    }
}

struct BandTestView: View {
    @State private var probe = BandProbe()

    var body: some View {
        List {
            Section {
                Button("Find band") { probe.start() }
                Button("Read battery") { probe.readBattery() }.disabled(!probe.canReadBattery)
                Button("Read sleep") { probe.readSleep() }.disabled(!probe.canReadSleep)
                Button("Copy log") { UIPasteboard.general.string = probe.log.joined(separator: "\n") }
            } footer: {
                Text("Close DuckDik first. The log can include your sleep data.")
            }
            Section("Log") {
                ForEach(Array(probe.log.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(size: 12, design: .monospaced))
                }
            }
        }
        .navigationTitle("Band test")
        .onDisappear { probe.stop() }
    }
}
#endif
