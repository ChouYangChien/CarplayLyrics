import CoreBluetooth
import Foundation

/// Experimental: a Bluetooth central scanning in the background can keep
/// the app process alive while a car / accessory is nearby. iOS may
/// still suspend us; this is a test toggle, default off.
final class BluetoothKeepAlive: NSObject, CBCentralManagerDelegate {
    private var central: CBCentralManager?

    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func stop() {
        central?.stopScan()
        central = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
    }
}
