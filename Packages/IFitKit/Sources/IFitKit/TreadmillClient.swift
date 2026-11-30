#if canImport(CoreBluetooth)
import Combine
import CoreBluetooth
import Foundation

/// A treadmill seen while scanning.
public struct DiscoveredTreadmill: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let name: String
}

public enum TreadmillError: LocalizedError, Equatable {
    case bluetoothUnavailable
    case notFound
    case connectionFailed
    case serviceMissing
    case handshakeFailed

    public var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable:
            "Bluetooth is off or not allowed for this app."
        case .notFound:
            "No treadmill found. Make sure it's on, and that Home Assistant and the iFIT app aren't connected to it."
        case .connectionFailed:
            "Couldn't connect to the treadmill."
        case .serviceMissing:
            "This doesn't look like an iFIT treadmill."
        case .handshakeFailed:
            "The treadmill didn't accept the connection. Check the model in Settings."
        }
    }
}

/// Connects to an iFIT treadmill and streams its telemetry.
///
/// Read-only by design, like ifit-ble: after the model's handshake it only
/// sends that model's keep-alive frames, never speed, incline, start or stop.
@MainActor
public final class TreadmillClient: NSObject, ObservableObject {
    public enum Status: Equatable {
        case idle
        case scanning
        case connecting
        case handshaking
        case streaming
        case failed(TreadmillError)
    }

    @Published public private(set) var status: Status = .idle
    @Published public private(set) var state: TreadmillState?
    /// Distance since this connection started, from belt speed.
    @Published public private(set) var distanceKm: Double = 0

    /// Called on every telemetry frame with the new state and distance.
    public var onTelemetry: ((TreadmillState, Double) -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var profile: TreadmillProfile = .fallback
    private var pollTask: Task<Void, Never>?
    private var lastFrame: Date?

    private var poweredOn: CheckedContinuation<Void, Error>?
    private var found: CheckedContinuation<CBPeripheral, Error>?
    private var connected: CheckedContinuation<Void, Error>?
    private var servicesReady: CheckedContinuation<Void, Error>?
    private var written: CheckedContinuation<Void, Error>?
    private var notified: CheckedContinuation<Void, Never>?

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public var isStreaming: Bool { status == .streaming }

    /// Scan for the nearest treadmill, connect with `profile`'s handshake and
    /// start streaming.
    public func connect(profile: TreadmillProfile, timeout: Duration = .seconds(20)) async throws {
        disconnect()
        self.profile = profile
        distanceKm = 0
        state = nil
        lastFrame = nil
        do {
            try await waitForPoweredOn()
            status = .scanning
            let peripheral = try await withTimeout(timeout, error: .notFound) {
                try await self.scan()
            }
            self.peripheral = peripheral
            peripheral.delegate = self
            status = .connecting
            try await withTimeout(.seconds(15), error: .connectionFailed) {
                try await self.connectPeripheral(peripheral)
            }
            try await withTimeout(.seconds(15), error: .serviceMissing) {
                try await self.discover(peripheral)
            }
            status = .handshaking
            for frame in profile.initFrames {
                try await write(frame)
                try await Task.sleep(for: IFit.initDelay)
            }
            status = .streaming
            startPolling()
        } catch let error as TreadmillError {
            fail(error)
            throw error
        } catch {
            fail(.handshakeFailed)
            throw TreadmillError.handshakeFailed
        }
    }

    /// Stop streaming and release the treadmill.
    public func disconnect() {
        pollTask?.cancel()
        pollTask = nil
        if central.isScanning { central.stopScan() }
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        writeCharacteristic = nil
        if case .failed = status { return }
        status = .idle
    }

    // MARK: - Steps

    private func waitForPoweredOn() async throws {
        switch central.state {
        case .poweredOn:
            return
        case .unauthorized, .unsupported, .poweredOff:
            throw TreadmillError.bluetoothUnavailable
        default:
            try await withTimeout(.seconds(5), error: .bluetoothUnavailable) {
                try await withCheckedThrowingContinuation { self.poweredOn = $0 }
            }
        }
    }

    private func scan() async throws -> CBPeripheral {
        try await withCheckedThrowingContinuation { continuation in
            found = continuation
            central.scanForPeripherals(withServices: nil)
        }
    }

    private func connectPeripheral(_ peripheral: CBPeripheral) async throws {
        try await withCheckedThrowingContinuation { continuation in
            connected = continuation
            central.connect(peripheral)
        }
    }

    private func discover(_ peripheral: CBPeripheral) async throws {
        try await withCheckedThrowingContinuation { continuation in
            servicesReady = continuation
            peripheral.discoverServices([CBUUID(string: IFit.serviceUUID)])
        }
    }

    private func write(_ frame: Frame) async throws {
        guard let peripheral, let writeCharacteristic else {
            throw TreadmillError.connectionFailed
        }
        try await withTimeout(.seconds(2), error: .connectionFailed) {
            try await withCheckedThrowingContinuation { continuation in
                self.written = continuation
                peripheral.writeValue(frame.data, for: writeCharacteristic, type: .withResponse)
            }
        }
        if frame.waitForResponse {
            _ = try? await withTimeout(IFit.responseTimeout, error: .connectionFailed) {
                await withCheckedContinuation { self.notified = $0 }
            }
            notified = nil
        }
    }

    private func startPolling() {
        let steps = profile.poll
        pollTask = Task { [weak self] in
            var index = 0
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    for frame in steps[index] {
                        try await self.write(frame)
                    }
                } catch {
                    if !Task.isCancelled { self.fail(.connectionFailed) }
                    return
                }
                index = (index + 1) % steps.count
                try? await Task.sleep(for: IFit.pollInterval)
            }
        }
    }

    private func fail(_ error: TreadmillError) {
        status = .failed(error)
        pollTask?.cancel()
        pollTask = nil
        if central.isScanning { central.stopScan() }
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        writeCharacteristic = nil
        resumeAll(throwing: error)
    }

    /// Run `operation`; if it hasn't finished after `duration`, fail whatever
    /// step it is waiting on with `error`. (A task-group race would hang:
    /// the losing child would wait on a continuation nobody resumes.)
    private func withTimeout<T>(
        _ duration: Duration,
        error: TreadmillError,
        _ operation: () async throws -> T
    ) async throws -> T {
        let timer = Task { [weak self] in
            try await Task.sleep(for: duration)
            self?.resumeAll(throwing: error)
        }
        defer { timer.cancel() }
        return try await operation()
    }

    private func resumeAll(throwing error: Error) {
        poweredOn?.resume(throwing: error); poweredOn = nil
        found?.resume(throwing: error); found = nil
        connected?.resume(throwing: error); connected = nil
        servicesReady?.resume(throwing: error); servicesReady = nil
        written?.resume(throwing: error); written = nil
        notified?.resume(); notified = nil
    }

    private func handle(notification data: Data) {
        notified?.resume()
        notified = nil
        guard let new = TelemetryParser.parse(model: profile.key, data: data) else { return }
        let now = Date()
        if let lastFrame, let previous = state {
            distanceKm += previous.speedKph * now.timeIntervalSince(lastFrame) / 3600
        }
        lastFrame = now
        state = new
        onTelemetry?(new, distanceKm)
    }
}

// MARK: - CoreBluetooth delegates (called on the main queue)

extension TreadmillClient: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                poweredOn?.resume(); poweredOn = nil
            case .unauthorized, .unsupported, .poweredOff:
                poweredOn?.resume(throwing: TreadmillError.bluetoothUnavailable); poweredOn = nil
                if status == .streaming { fail(.bluetoothUnavailable) }
            default:
                break
            }
        }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        MainActor.assumeIsolated {
            guard IFit.isTreadmill(name: name), let pending = self.found else { return }
            central.stopScan()
            self.found = nil
            pending.resume(returning: peripheral)
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            connected?.resume(); connected = nil
        }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            connected?.resume(throwing: TreadmillError.connectionFailed); connected = nil
        }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            guard self.peripheral == peripheral else { return }
            if status == .idle { return }
            fail(.connectionFailed)
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil,
                  let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: IFit.serviceUUID) })
            else {
                servicesReady?.resume(throwing: TreadmillError.serviceMissing); servicesReady = nil
                return
            }
            peripheral.discoverCharacteristics(
                [CBUUID(string: IFit.writeCharacteristicUUID), CBUUID(string: IFit.notifyCharacteristicUUID)],
                for: service
            )
        }
    }

    nonisolated public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            let characteristics = service.characteristics ?? []
            guard error == nil,
                  let write = characteristics.first(where: { $0.uuid == CBUUID(string: IFit.writeCharacteristicUUID) }),
                  let notify = characteristics.first(where: { $0.uuid == CBUUID(string: IFit.notifyCharacteristicUUID) })
            else {
                servicesReady?.resume(throwing: TreadmillError.serviceMissing); servicesReady = nil
                return
            }
            writeCharacteristic = write
            peripheral.setNotifyValue(true, for: notify)
        }
    }

    nonisolated public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            if error == nil, characteristic.isNotifying {
                servicesReady?.resume()
            } else {
                servicesReady?.resume(throwing: TreadmillError.serviceMissing)
            }
            servicesReady = nil
        }
    }

    nonisolated public func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            if error == nil {
                written?.resume()
            } else {
                written?.resume(throwing: TreadmillError.connectionFailed)
            }
            written = nil
        }
    }

    nonisolated public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let data = characteristic.value else { return }
        MainActor.assumeIsolated {
            handle(notification: data)
        }
    }
}
#endif
