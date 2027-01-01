import CoreBluetooth
import Foundation

/// Reads heart rate, sleep, steps and battery from an H59 band. It only reads: no clock set, no settings written, nothing deleted.
@MainActor
final class BandSync: NSObject {
    struct Result {
        var heart: [HeartSample] = []
        var nights: [BandNight] = []
        var hrv: [BandReading] = []
        var stress: [BandReading] = []
        var activity: [BandActivity] = []
        var battery: BandBattery?
    }

    private static let uart = CBUUID(string: "6E40FFF0-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let uartWrite = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let uartNotify = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let bulk = CBUUID(string: "DE5BF728-D711-4E47-AF26-65E3012A5DC7")
    private static let bulkWrite = CBUUID(string: "DE5BF72A-D711-4E47-AF26-65E3012A5DC7")
    private static let bulkNotify = CBUUID(string: "DE5BF729-D711-4E47-AF26-65E3012A5DC7")

    /// True once Bluetooth was allowed (from You → Band test). Home never asks on its own.
    static var isAllowed: Bool { CBManager.authorization == .allowedAlways }

    /// The band last connected to, so it can be reconnected with the app in the background, where scanning for
    /// it by name doesn't work.
    private static let knownKey = "bandPeripheral"
    static func forgetPeripheral() { AppGroup.defaults.removeObject(forKey: knownKey) }

    private var central: CBCentralManager?
    private var band: CBPeripheral?
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private var listening: Set<CBUUID> = []

    private var onReady: ((Bool) -> Void)?
    /// Takes each notification and says whether the reply is complete.
    private var onData: ((CBUUID, [UInt8]) -> Bool)?
    private var onReply: ((Bool) -> Void)?

    /// Today and the `days - 1` days before it, then the stored nights. Nil when the band can't be reached.
    func read(days: Int) async -> Result? {
        defer { disconnect() }
        guard await connect() else {
            // It may be a new band: look for it by name next time.
            Self.forgetPeripheral()
            return nil
        }
        var result = Result()
        let calendar = Calendar.current
        let now = Date.now
        var answered = false

        // A read request with no payload. A band that doesn't answer it just leaves the battery unknown.
        _ = await request(frame(0x03, []), to: Self.uartWrite) { id, bytes in
            guard id == Self.uartNotify, let battery = BandDecoder.battery(bytes) else { return false }
            result.battery = battery
            return true
        }

        // The night first: a sync from the lock screen has little time.
        var message: [UInt8] = []
        let slept = await request(bulkFrame(0x27, [0xFF, 0x01]), to: Self.bulkWrite) { id, bytes in
            guard id == Self.bulkNotify else { return false }
            // Skip anything before a sleep reply starts.
            if message.isEmpty, !(bytes.count >= 2 && bytes[0] == 0xBC && bytes[1] == 0x27) { return false }
            message += bytes
            return BandDecoder.bulkLength(message).map { message.count >= $0 } ?? false
        }
        if slept { result.nights = BandDecoder.nights(message, today: now) }
        for daysAgo in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) else { continue }
            let midnight = calendar.startOfDay(for: day)
            var history = BandDecoder.HeartHistory()
            let complete = await request(frame(0x15, Self.wallClock(midnight)), to: Self.uartWrite) { id, bytes in
                if id == Self.uartNotify { history.add(bytes) }
                return history.isComplete
            }
            // Keep what arrived even if the last frame got lost.
            result.heart += history.samples(midnight: midnight, now: now)
            if complete { answered = true } else if daysAgo == 0 { break }
            result.stress += await slots(0x37, daysAgo: daysAgo, midnight: midnight, now: now)
            result.hrv += await slots(0x39, daysAgo: daysAgo, midnight: midnight, now: now)
            result.activity += await steps(daysAgo: daysAgo, midnight: midnight, now: now)
        }

        return answered || slept ? result : nil
    }

    // MARK: Requests

    private func slots(_ command: UInt8, daysAgo: Int, midnight: Date, now: Date) async -> [BandReading] {
        var history = BandDecoder.SlotHistory(command: command)
        _ = await request(frame(command, [UInt8(daysAgo)]), to: Self.uartWrite) { id, bytes in
            if id == Self.uartNotify { history.add(bytes) }
            return history.isComplete
        }
        return history.readings(midnight: midnight, now: now)
    }

    /// Command 0x43 only reads; the bytes after the day are constants from the community notes.
    private func steps(daysAgo: Int, midnight: Date, now: Date) async -> [BandActivity] {
        var history = BandDecoder.StepHistory()
        _ = await request(frame(0x43, [UInt8(daysAgo), 0x0F, 0x00, 0x5F, 0x01]), to: Self.uartWrite) { id, bytes in
            if id == Self.uartNotify { history.add(bytes) }
            return history.isComplete
        }
        return history.activity(midnight: midnight, now: now)
    }

    private func connect() async -> Bool {
        await withCheckedContinuation { continuation in
            var done = false
            let finish: (Bool) -> Void = { [weak self] ok in
                guard !done else { return }
                done = true
                self?.onReady = nil
                continuation.resume(returning: ok)
            }
            onReady = finish
            central = CBCentralManager(delegate: self, queue: .main)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(10))
                finish(false)
            }
        }
    }

    private func request(_ bytes: [UInt8], to id: CBUUID, reply: @escaping (CBUUID, [UInt8]) -> Bool) async -> Bool {
        guard let band, band.state == .connected, let target = characteristics[id] else { return false }
        return await withCheckedContinuation { continuation in
            var done = false
            let finish: (Bool) -> Void = { [weak self] ok in
                guard !done else { return }
                done = true
                self?.onData = nil
                self?.onReply = nil
                continuation.resume(returning: ok)
            }
            onData = reply
            onReply = finish
            let type: CBCharacteristicWriteType = target.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            band.writeValue(Data(bytes), for: target, type: type)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                finish(false)
            }
        }
    }

    private func disconnect() {
        central?.stopScan()
        if let band { central?.cancelPeripheralConnection(band) }
        band = nil
        central = nil
        characteristics = [:]
        listening = []
    }

    /// The band counts local wall-clock time as if it were UTC.
    private static func wallClock(_ date: Date) -> [UInt8] {
        let seconds = UInt32(date.timeIntervalSince1970) + UInt32(bitPattern: Int32(TimeZone.current.secondsFromGMT(for: date)))
        return (0..<4).map { UInt8(truncatingIfNeeded: seconds >> ($0 * 8)) }
    }

    /// 16 bytes: command, payload, and the sum of the first 15 as a checksum.
    private func frame(_ id: UInt8, _ payload: [UInt8]) -> [UInt8] {
        var frame = [id] + payload
        frame += [UInt8](repeating: 0, count: 15 - frame.count)
        frame.append(frame.reduce(0, &+))
        return frame
    }

    private func bulkFrame(_ id: UInt8, _ body: [UInt8]) -> [UInt8] {
        let crc = BandDecoder.crc16(body)
        return [0xBC, id, UInt8(body.count), 0, UInt8(crc & 0xFF), UInt8(crc >> 8)] + body
    }

    private func use(_ peripheral: CBPeripheral) {
        central?.stopScan()
        band = peripheral
        peripheral.delegate = self
        central?.connect(peripheral)
    }
}

// The central runs on the main queue, so its callbacks arrive on the main actor.
extension BandSync: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            if central.state != .unknown, central.state != .resetting { onReady?(false) }
            return
        }
        // A band the iPhone is already connected to doesn't show up in a scan, so ask iOS for it first.
        let known = [Self.uart, Self.bulk] + ["180A", "180D", "180F", "1812"].map { CBUUID(string: $0) }
        if let connected = central.retrieveConnectedPeripherals(withServices: known)
            .first(where: { $0.name?.hasPrefix("H59") == true }) {
            use(connected)
        } else if let id = AppGroup.defaults.string(forKey: Self.knownKey).flatMap(UUID.init),
                  let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            use(known)
        } else {
            central.scanForPeripherals(withServices: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        if band == nil, name?.hasPrefix("H59") == true { use(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        AppGroup.defaults.set(peripheral.identifier.uuidString, forKey: Self.knownKey)
        peripheral.discoverServices([Self.uart, Self.bulk])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        onReady?(false)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        onReady?(false)
        onReply?(false)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            characteristics[c.uuid] = c
            if c.uuid == Self.uartNotify || c.uuid == Self.bulkNotify { peripheral.setNotifyValue(true, for: c) }
        }
    }

    /// Ready once we're listening on both channels.
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard error == nil, c.isNotifying else { return }
        listening.insert(c.uuid)
        if listening.count == 2 { onReady?(true) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let data = c.value, onData?(c.uuid, [UInt8](data)) == true else { return }
        onReply?(true)
    }
}
