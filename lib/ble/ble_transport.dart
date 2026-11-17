import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';

import '../core/framing.dart';
import 'chat_link.dart';

final class NearbyPeer {
  NearbyPeer(this.peripheral, this.rssi);
  final Peripheral peripheral;
  final int rssi;
  String get id => peripheral.uuid.toString();
}

/// Exactly one role and one peer per transport instance. No Internet APIs.
final class BleTransport implements ChatLink {
  static final rxUuid = UUID.fromString('270b1001-3930-4d46-a7c2-339d0e00c001');
  static final txUuid = UUID.fromString('270b1002-3930-4d46-a7c2-339d0e00c001');
  final _packets = StreamController<Uint8List>.broadcast();
  final _links = StreamController<bool>.broadcast();
  final _peers = StreamController<NearbyPeer>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final _assembler = Reassembler();
  CentralManager? _centralManager;
  PeripheralManager? _peripheralManager;
  Peripheral? _remotePeripheral;
  Central? _remoteCentral;
  GATTCharacteristic? _rx;
  GATTCharacteristic? _tx;
  UUID? _serviceUuid;
  bool _closed = false;
  bool _connected = false;
  bool _scanning = false;
  bool _advertising = false;
  bool _connecting = false;
  int _packetId = 0;
  int _payload = 20;
  Future<void> _outbound = Future.value();
  Future<void> _incomingWrites = Future.value();
  Timer? _scanTimer;

  @override
  Stream<Uint8List> get packets => _packets.stream;
  Stream<bool> get links => _links.stream;
  Stream<NearbyPeer> get peers => _peers.stream;
  Stream<String> get errors => _errors.stream;

  void _report(Object error) {
    if (!_closed) _errors.add('Bluetooth : ${error.toString()}');
  }

  void _link(bool value) {
    if (_closed || _connected == value) return;
    _connected = value;
    if (!value) _assembler.clear();
    _links.add(value);
  }

  void _receive(Uint8List frame) {
    if (_closed || !_connected) return;
    try {
      final packet = _assembler.add(frame);
      if (packet != null) _packets.add(packet);
    } on FormatException {
      // Untrusted radio data must never reach the UI or crash the stream.
    }
  }

  Future<void> _ready(BluetoothLowEnergyManager manager) async {
    // CoreBluetooth initializes asynchronously and presents its own iOS dialog.
    final deadline = DateTime.now().add(const Duration(seconds: 45));
    var asked = false;
    while (!_closed && DateTime.now().isBefore(deadline)) {
      final state = manager.state;
      if (state == BluetoothLowEnergyState.poweredOn) return;
      if (state == BluetoothLowEnergyState.unauthorized) {
        if (!Platform.isAndroid) {
          throw StateError(
            'Autorisez le Bluetooth dans les réglages de NexoBluth.',
          );
        }
        if (!asked && !await manager.authorize()) {
          throw StateError('Permission Bluetooth refusée.');
        }
        asked = true;
      } else if (state == BluetoothLowEnergyState.poweredOff) {
        throw StateError('Activez le Bluetooth puis réessayez.');
      } else if (state == BluetoothLowEnergyState.unsupported) {
        throw StateError('Ce téléphone ne prend pas en charge ce rôle BLE.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw StateError('Initialisation Bluetooth interrompue.');
  }

  void _watchState(BluetoothLowEnergyManager manager) {
    _subscriptions.add(
      manager.stateChanged.listen((event) {
        if (_connected && event.state != BluetoothLowEnergyState.poweredOn) {
          _link(false);
        }
      }, onError: _report),
    );
  }

  Future<void> host(String serviceUuid) async {
    _serviceUuid = UUID.fromString(serviceUuid);
    final manager = _peripheralManager = PeripheralManager();
    _watchState(manager);
    _subscriptions.add(
      manager.characteristicNotifyStateChanged.listen((event) {
        if (_closed || event.characteristic.uuid != txUuid) return;
        if (event.state && _remoteCentral == null) {
          _remoteCentral = event.central;
          _tx = event.characteristic;
          _link(true);
          // Keep 20-byte notifications until the negotiated limit is available.
          unawaited(
            manager
                .getMaximumNotifyLength(event.central)
                .then((value) {
                  if (!_closed) _payload = value.clamp(20, 180);
                })
                .catchError((Object error) {
                  _report(error);
                }),
          );
        } else if (!event.state && event.central.uuid == _remoteCentral?.uuid) {
          _link(false);
        }
      }, onError: _report),
    );
    _subscriptions.add(
      manager.characteristicWriteRequested.listen((event) {
        _incomingWrites = _incomingWrites
            .then((_) async {
              if (_closed) return;
              if (!_connected ||
                  event.central.uuid != _remoteCentral?.uuid ||
                  event.characteristic.uuid != rxUuid ||
                  event.request.offset != 0 ||
                  event.request.value.length > 512) {
                await manager.respondWriteRequestWithError(
                  event.request,
                  error: GATTError.writeNotPermitted,
                );
                return;
              }
              // ATT response only acknowledges the fragment, not decrypted delivery.
              await manager.respondWriteRequest(event.request);
              _receive(event.request.value);
            })
            .catchError((Object error) {
              _report(error);
            });
      }, onError: _report),
    );
    if (Platform.isAndroid) {
      _subscriptions.add(
        manager.connectionStateChanged.listen((event) {
          if (event.central.uuid == _remoteCentral?.uuid &&
              event.state == ConnectionState.disconnected) {
            _link(false);
          }
        }, onError: _report),
      );
    }
    await _ready(manager);
    if (_closed) return;
    _rx = GATTCharacteristic.mutable(
      uuid: rxUuid,
      properties: [GATTCharacteristicProperty.write],
      permissions: [GATTCharacteristicPermission.write],
      descriptors: [],
    );
    _tx = GATTCharacteristic.mutable(
      uuid: txUuid,
      properties: [GATTCharacteristicProperty.notify],
      permissions: [],
      descriptors: [],
    );
    await manager.removeAllServices();
    if (_closed) return;
    await manager.addService(
      GATTService(
        uuid: _serviceUuid!,
        isPrimary: true,
        includedServices: [],
        characteristics: [_rx!, _tx!],
      ),
    );
    if (_closed) {
      await manager.removeAllServices();
      return;
    }
    // UUID only: fits legacy 31-byte advertisements; no secret/name is advertised.
    await manager.startAdvertising(
      Advertisement(serviceUUIDs: [_serviceUuid!]),
    );
    _advertising = true;
    if (_closed) {
      await manager.stopAdvertising();
      await manager.removeAllServices();
    }
  }

  Future<void> scan(String serviceUuid) async {
    _serviceUuid = UUID.fromString(serviceUuid);
    final manager = _centralManager = CentralManager();
    _watchState(manager);
    _subscriptions.add(
      manager.discovered.listen((event) {
        if (!_closed && _scanning) {
          _peers.add(NearbyPeer(event.peripheral, event.rssi));
        }
      }, onError: _report),
    );
    _subscriptions.add(
      manager.characteristicNotified.listen((event) {
        if (event.peripheral.uuid == _remotePeripheral?.uuid &&
            event.characteristic.uuid == txUuid) {
          _receive(event.value);
        }
      }, onError: _report),
    );
    _subscriptions.add(
      manager.connectionStateChanged.listen((event) {
        if (event.peripheral.uuid == _remotePeripheral?.uuid &&
            event.state == ConnectionState.disconnected) {
          _link(false);
        }
      }, onError: _report),
    );
    await _ready(manager);
    if (_closed) return;
    _scanning = true;
    await manager.startDiscovery(serviceUUIDs: [_serviceUuid!]);
    if (_closed) {
      await manager.stopDiscovery();
      return;
    }
    _scanTimer = Timer(const Duration(seconds: 25), () {
      unawaited(
        _stopScan().catchError((Object error) {
          _report(error);
        }),
      );
    });
  }

  Future<void> _stopScan() async {
    _scanTimer?.cancel();
    if (!_scanning) return;
    _scanning = false;
    await _centralManager?.stopDiscovery();
  }

  Future<void> connect(NearbyPeer peer) async {
    if (_connecting || _closed) return;
    _connecting = true;
    final manager = _centralManager!;
    _remotePeripheral = peer.peripheral;
    try {
      await _stopScan();
      await manager
          .connect(peer.peripheral)
          .timeout(const Duration(seconds: 15));
      if (_closed) {
        await manager.disconnect(peer.peripheral);
        return;
      }
      final services = await manager
          .discoverGATT(peer.peripheral)
          .timeout(const Duration(seconds: 15));
      final service = services.firstWhere((s) => s.uuid == _serviceUuid);
      _rx = service.characteristics.firstWhere(
        (c) =>
            c.uuid == rxUuid &&
            c.properties.contains(GATTCharacteristicProperty.write),
      );
      _tx = service.characteristics.firstWhere(
        (c) =>
            c.uuid == txUuid &&
            c.properties.contains(GATTCharacteristicProperty.notify),
      );
      // A 20-byte baseline needs no explicit Android-only MTU negotiation.
      _payload = min(
        180,
        await manager.getMaximumWriteLength(
          peer.peripheral,
          type: GATTCharacteristicWriteType.withResponse,
        ),
      );
      if (_closed) return;
      await manager
          .setCharacteristicNotifyState(peer.peripheral, _tx!, state: true)
          .timeout(const Duration(seconds: 10));
      _link(true);
    } catch (_) {
      try {
        await manager.disconnect(peer.peripheral);
      } catch (_) {
        /* Radio may already be off. */
      }
      rethrow;
    } finally {
      _connecting = false;
    }
  }

  @override
  Future<void> send(Uint8List packet) {
    final operation = _outbound.then((_) async {
      if (_closed || !_connected) throw StateError('Téléphone déconnecté.');
      final frames = Framing.split(packet, _packetId++ & 0xffffffff, _payload);
      for (final frame in frames) {
        if (_closed || !_connected) throw StateError('Connexion interrompue.');
        final manager = _centralManager;
        if (manager != null) {
          await manager
              .writeCharacteristic(
                _remotePeripheral!,
                _rx!,
                value: frame,
                type: GATTCharacteristicWriteType.withResponse,
              )
              .timeout(const Duration(seconds: 5));
        } else {
          await _peripheralManager!
              .notifyCharacteristic(_remoteCentral!, _tx!, value: frame)
              .timeout(const Duration(seconds: 5));
        }
      }
    });
    _outbound = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> openSettings() async {
    await (_centralManager ?? _peripheralManager)?.showAppSettings();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _scanTimer?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    Future<void> attempt(Future<void> Function() action) async {
      try {
        await action().timeout(const Duration(seconds: 3));
      } catch (_) {
        /* Best effort after radio loss. */
      }
    }

    await attempt(_stopScan);
    final central = _centralManager;
    final peripheral = _peripheralManager;
    if (central != null && _remotePeripheral != null) {
      await attempt(() => central.disconnect(_remotePeripheral!));
    }
    if (peripheral != null) {
      if (_advertising) await attempt(peripheral.stopAdvertising);
      if (Platform.isAndroid && _remoteCentral != null) {
        await attempt(() => peripheral.disconnect(_remoteCentral!));
      }
      await attempt(peripheral.removeAllServices);
    }
    _assembler.clear();
    await _packets.close();
    await _links.close();
    await _peers.close();
    await _errors.close();
  }
}
