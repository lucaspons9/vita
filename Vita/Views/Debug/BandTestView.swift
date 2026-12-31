#if DEBUG
import CoreBluetooth
import SwiftUI

/// Debug-only probe for an H59 band. It reads stored data, can start a live measurement, and shows the raw replies.
/// It writes no settings.
/// Protocol facts: github.com/guidojacoo/bandinha, docs/BLE_PROTOCOL.md (not yet verified on this band).
@Observable
final class BandProbe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let uart = CBUUID(string: "6E40FFF0-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let uartWrite = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let uartNotify = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let bulk = CBUUID(string: "DE5BF728-D711-4E47-AF26-65E3012A5DC7")
    private static let bulkWrite = CBUUID(string: "DE5BF72A-D711-4E47-AF26-65E3012A5DC7")
    private static let bulkNotify = CBUUID(string: "DE5BF729-D711-4E47-AF26-65E3012A5DC7")
    /// The standard Bluetooth heart rate value, which may carry beat-to-beat (RR) intervals.
    private static let heartMeasurement = CBUUID(string: "2A37")

    private(set) var log: [String] = []
    private(set) var writable: Set<CBUUID> = []
    var canReadBattery: Bool { writable.contains(Self.uartWrite) }
    var canReadSleep: Bool { writable.contains(Self.bulkWrite) }
    private(set) var isReadingAll = false
    private(set) var isTestingHRV = false
    var isBusy: Bool { isReadingAll || isTestingHRV }
    private var fullRead: Task<Void, Never>?
    private var hrvTest: Task<Void, Never>?
    private var liveType: UInt8?
    private var testStart: Date?

    private var central: CBCentralManager?
    private var band: CBPeripheral?
    private var characteristics: [CBUUID: CBCharacteristic] = [:]

    func start() {
        stop()
        log = []
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func stop() {
        fullRead?.cancel()
        isReadingAll = false
        hrvTest?.cancel()
        stopLive()
        endHRVTest()
        central?.stopScan()
        if let band { central?.cancelPeripheralConnection(band) }
        band = nil
        characteristics = [:]
        writable = []
    }

    func clearLog() { log = [] }

    func readBattery() { command(0x03) }

    func readSleep() { bulkCommand(0x27, [0xFF, 0x01]) }

    /// Asks for everything we know how to read, for today and yesterday, one request at a time so
    /// each reply lands under its own heading. Nothing here changes the band: no clock set, no settings write.
    func readAll() {
        var steps: [(String, () -> Void)] = [
            ("Battery", { self.readBattery() }),
            ("Heart rate logging settings", { self.command(0x16, [0x01]) }),
        ]
        for day in [UInt8(0), 1] {
            let name = day == 0 ? "today" : "yesterday"
            steps += [
                ("Heart rate, \(name)", { self.command(0x15, Self.midnight(daysAgo: Int(day))) }),
                ("Stress, \(name)", { self.command(0x37, [day]) }),
                ("HRV, \(name)", { self.command(0x39, [day]) }),
                ("Steps, \(name)", { self.command(0x43, [day, 0x0F, 0x00, 0x5F, 0x01]) }),
                ("SpO2, \(name)", { self.bulkCommand(0x2A, [0 &- day]) }),
            ]
        }
        steps.append(("Sleep", { self.readSleep() }))

        isReadingAll = true
        fullRead = Task { @MainActor in
            for (title, request) in steps {
                log.append("## \(title)")
                request()
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
            }
            log.append("## Full read done")
            isReadingAll = false
        }
    }

    /// Looks for what the band's HRV number is made of: runs a live heart rate and then a live HRV measurement,
    /// logs every reply with the seconds since the start, and ends with today's stored HRV.
    /// Command codes are from community notes (0x69 start, 0x6A stop; type 1 heart rate, 10 HRV).
    func testHRV() {
        isTestingHRV = true
        testStart = .now
        UIApplication.shared.isIdleTimerDisabled = true
        hrvTest = Task { @MainActor in
            for (title, type, seconds) in [("Live heart rate", UInt8(1), 45), ("Live HRV", UInt8(10), 150)] {
                log.append("## \(title), \(seconds) s")
                liveType = type
                command(0x69, [type, 1])
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
                stopLive()
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
            }
            log.append("## HRV history, today")
            command(0x39, [0])
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            log.append("## HRV test done")
            endHRVTest()
        }
    }

    private func stopLive() {
        guard let type = liveType else { return }
        command(0x6A, [type, 0, 0])
        liveType = nil
    }

    private func endHRVTest() {
        isTestingHRV = false
        testStart = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Seconds since the HRV test began, in front of each received line while it runs.
    private var stamp: String {
        testStart.map { String(format: "%6.1f ", Date.now.timeIntervalSince($0)) } ?? ""
    }

    /// Flags, then the heart rate (one or two bytes), maybe energy (two), then RR intervals in 1/1024 s.
    private func logHeartMeasurement(_ bytes: [UInt8]) {
        log.append(stamp + "2A37 ← " + hex(bytes))
        guard let flags = bytes.first else { return }
        var at = flags & 0x01 == 0 ? 2 : 3
        if flags & 0x08 != 0 { at += 2 }
        guard flags & 0x10 != 0 else { return }
        var intervals: [Int] = []
        while at + 1 < bytes.count {
            intervals.append((Int(bytes[at]) | Int(bytes[at + 1]) << 8) * 1000 / 1024)
            at += 2
        }
        log.append("RR ms: " + intervals.map(String.init).joined(separator: " "))
    }

    /// The device information every Bluetooth gadget may publish: maker, hardware and firmware.
    private static let deviceInfo = ["2A29", "2A27", "2A26"].map { CBUUID(string: $0) }

    /// Local midnight as seconds, low byte first, counting the wall clock as if it were UTC.
    /// Unverified: the notes don't say which timezone the band expects.
    private static func midnight(daysAgo: Int) -> [UInt8] {
        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now)!
        let start = Calendar.current.startOfDay(for: day)
        let seconds = UInt32(start.timeIntervalSince1970) + UInt32(bitPattern: Int32(TimeZone.current.secondsFromGMT(for: start)))
        return (0..<4).map { UInt8(truncatingIfNeeded: seconds >> ($0 * 8)) }
    }

    /// 16 bytes: command, payload, and the sum of the first 15 as a checksum.
    private func command(_ id: UInt8, _ payload: [UInt8] = []) {
        var frame = [id] + payload
        frame += [UInt8](repeating: 0, count: 15 - frame.count)
        frame.append(frame.reduce(0, &+))
        send(frame, to: Self.uartWrite)
    }

    private func bulkCommand(_ id: UInt8, _ body: [UInt8]) {
        let crc = Self.crc16(body)
        send([0xBC, id, UInt8(body.count), 0, UInt8(crc & 0xFF), UInt8(crc >> 8)] + body, to: Self.bulkWrite)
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
        hrvTest?.cancel()
        liveType = nil
        endHRVTest()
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
            if [Self.uartNotify, Self.bulkNotify, Self.heartMeasurement].contains(c.uuid) {
                peripheral.setNotifyValue(true, for: c)
            }
            if Self.deviceInfo.contains(c.uuid) { peripheral.readValue(for: c) }
        }
    }

    /// A command can be sent once we're listening for its reply.
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard error == nil, c.isNotifying, c.uuid != Self.heartMeasurement else { return }
        writable.insert(c.uuid == Self.uartNotify ? Self.uartWrite : Self.bulkWrite)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let data = c.value else { return }
        let bytes = [UInt8](data)
        if Self.deviceInfo.contains(c.uuid) {
            log.append("Device info \(c.uuid.uuidString): \(String(decoding: data, as: UTF8.self))")
            return
        }
        if c.uuid == Self.heartMeasurement {
            logHeartMeasurement(bytes)
            return
        }
        log.append(stamp + "← " + hex(bytes))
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
                Button(probe.isReadingAll ? "Reading… (about 40 s)" : "Full read") { probe.readAll() }
                    .disabled(!probe.canReadBattery || !probe.canReadSleep || probe.isBusy)
                Button(probe.isTestingHRV ? "Measuring… (about 3½ min)" : "HRV test") { probe.testHRV() }
                    .disabled(!probe.canReadBattery || probe.isBusy)
                Button("Copy log") { UIPasteboard.general.string = probe.log.joined(separator: "\n") }
                Button("Clear log", role: .destructive) { probe.clearLog() }
            } footer: {
                Text("Close DuckDik first. For the HRV test, wear the band snugly, sit still and keep this screen open. The log can include your sleep and heart data.")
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
