import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart';

import '../core/framing.dart';
import '../core/invitation.dart';
import '../lora/meshtastic_wire.dart';
import '../mesh/identity.dart';
import '../mesh/mesh_link.dart';

final class RadioCandidate {
  RadioCandidate(this.peripheral, this.name, this.rssi);
  final Peripheral peripheral;
  final String name;
  final int rssi;
}

final class _Channel {
  _Channel(
    this.key, {
    this.peripheral,
    this.central,
    required this.rx,
    required this.tx,
  });
  final String key;
  final Peripheral? peripheral;
  final Central? central;
  final GATTCharacteristic rx, tx;
  final Reassembler assembler = Reassembler();
  final List<Uint8List> early = [];
  Future<void> queue = Future.value();
  String? remote;
  bool ready = false, closed = false;
  int payload = 20, sequence = 0;
  DateTime lastSeen = DateTime.now();
}

/// Native multi-neighbor GATT adapter. All phones advertise AND scan.
final class MeshNetwork extends ChangeNotifier implements MeshLink {
  MeshNetwork(this.nodeId);
  final String nodeId;
  static final service = UUID.fromString(
    '6e65786f-626c-4274-9102-b2a092086501',
  );
  static final rxId = UUID.fromString('6e65786f-626c-4274-9102-b2a092086502');
  static final txId = UUID.fromString('6e65786f-626c-4274-9102-b2a092086503');
  final _arrivals = StreamController<MeshArrival>.broadcast();
  final _changes = StreamController<void>.broadcast();
  final List<StreamSubscription<dynamic>> _subs = [];
  final Map<String, _Channel> _channels = {};
  final Map<String, DateTime> _attempts = {};
  final Map<String, RadioCandidate> radios = {};
  final List<Peripheral> _candidates = [];
  CentralManager? _central;
  PeripheralManager? _peripheral;
  GATTCharacteristic? _rx, _tx;
  Timer? _scanCycle, _scanStop, _heartbeat;
  bool running = false, busy = false, scanning = false, _connecting = false;
  bool radioBusy = false;
  String? error;
  int _epoch = 0;
  bool _disposed = false;
  _MeshtasticConnection? _radio;
  Future<void> _serverWrites = Future.value();
  int _pendingWrites = 0;

  @override
  Stream<MeshArrival> get arrivals => _arrivals.stream;
  @override
  Stream<void> get changes => _changes.stream;
  @override
  List<MeshPeer> get peers {
    final ids = _channels.values
        .where((c) => c.remote != null && !c.closed)
        .map((c) => c.remote!)
        .toSet();
    return [
      for (final id in ids)
        MeshPeer('ble:$id', 'Voisin ${id.substring(0, 6)}', Bearer.bluetooth),
      if (_radio?.ready == true)
        MeshPeer(
          _radio!.id,
          'Meshtastic · canal ${_radio!.channelIndex}',
          Bearer.lora,
        ),
    ];
  }

  String get radioStatus => _radio?.status ?? 'Aucun boîtier connecté';
  void _notify() {
    if (!_disposed) {
      notifyListeners();
      _changes.add(null);
    }
  }

  void _report(Object exception) {
    if (!_disposed) {
      error = '$exception';
      notifyListeners();
    }
  }

  void _background(Future<void> task) => unawaited(task.catchError(_report));

  Future<void> _authorize(BluetoothLowEnergyManager manager, int epoch) async {
    var requested = false;
    for (var n = 0; n < 300 && epoch == _epoch; n++) {
      switch (manager.state) {
        case BluetoothLowEnergyState.poweredOn:
          return;
        case BluetoothLowEnergyState.poweredOff:
          throw StateError('Activez le Bluetooth.');
        case BluetoothLowEnergyState.unsupported:
          throw StateError('Rôle BLE non pris en charge sur ce téléphone.');
        case BluetoothLowEnergyState.unauthorized:
          if (!Platform.isAndroid) {
            throw StateError('Autorisez le Bluetooth dans les réglages.');
          }
          if (!requested) {
            requested = true;
            if (!await manager.authorize()) {
              throw StateError('Permission Bluetooth refusée.');
            }
          }
        case BluetoothLowEnergyState.unknown:
          break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw StateError('Initialisation Bluetooth interrompue.');
  }

  Future<void> start() async {
    if (running || busy) return;
    busy = true;
    error = null;
    final epoch = ++_epoch;
    _notify();
    try {
      final central = _central = CentralManager();
      final peripheral = _peripheral = PeripheralManager();
      await _authorize(central, epoch);
      await _authorize(peripheral, epoch);
      if (epoch != _epoch) return;
      _rx = GATTCharacteristic.mutable(
        uuid: rxId,
        properties: [GATTCharacteristicProperty.write],
        permissions: [GATTCharacteristicPermission.write],
        descriptors: [],
      );
      _tx = GATTCharacteristic.mutable(
        uuid: txId,
        properties: [GATTCharacteristicProperty.notify],
        permissions: [],
        descriptors: [],
      );
      _subs.add(
        central.discovered.listen((e) {
          if (!running) return;
          final services = e.advertisement.serviceUUIDs;
          if (services.contains(UUID.fromString(MeshtasticWire.service))) {
            if (radios.length < 20 ||
                radios.containsKey(e.peripheral.uuid.toString())) {
              radios[e.peripheral.uuid.toString()] = RadioCandidate(
                e.peripheral,
                e.advertisement.name ?? 'Meshtastic',
                e.rssi,
              );
              notifyListeners();
            }
          } else if (services.contains(service) && _candidates.length < 12) {
            if (!_candidates.any((p) => p.uuid == e.peripheral.uuid)) {
              _candidates.add(e.peripheral);
            }
            _background(_connectNext(epoch));
          }
        }, onError: _report),
      );
      _subs.add(
        central.characteristicNotified.listen((e) {
          if (_radio?.peripheral.uuid == e.peripheral.uuid) {
            _radio!.notified(e.characteristic);
            return;
          }
          final c = _channels['out:${e.peripheral.uuid}'];
          if (c != null && e.characteristic.uuid == txId) _frame(c, e.value);
        }, onError: _report),
      );
      _subs.add(
        central.connectionStateChanged.listen((e) {
          if (e.state != ConnectionState.disconnected) return;
          if (_radio?.peripheral.uuid == e.peripheral.uuid) {
            _radio!.lost();
            _notify();
          }
          _drop('out:${e.peripheral.uuid}');
        }, onError: _report),
      );
      _subs.add(
        peripheral.characteristicNotifyStateChanged.listen((e) {
          if (e.characteristic.uuid != txId || !running) return;
          final key = 'in:${e.central.uuid}';
          if (!e.state) {
            _drop(key);
            return;
          }
          if (_channels.containsKey(key) ||
              _channels.values.where((c) => c.central != null).length >= 3) {
            return;
          }
          final c = _Channel(
            key,
            central: e.central,
            rx: _rx!,
            tx: e.characteristic,
          )..ready = true;
          _channels[key] = c;
          _background(() async {
            try {
              c.payload = (await peripheral.getMaximumNotifyLength(e.central))
                  .clamp(20, 180);
            } catch (_) {
              c.payload = 20;
            }
            await _sendChannel(c, Uint8List.fromList([1, ...unhex(nodeId)]));
          }());
        }, onError: _report),
      );
      _subs.add(
        peripheral.characteristicWriteRequested.listen((e) {
          final c = _channels['in:${e.central.uuid}'];
          if (_pendingWrites >= 24) return;
          _pendingWrites++;
          _serverWrites = _serverWrites
              .then((_) async {
                try {
                  if (!running ||
                      c == null ||
                      c.closed ||
                      e.characteristic.uuid != rxId ||
                      e.request.offset != 0 ||
                      e.request.value.length > 512) {
                    await peripheral.respondWriteRequestWithError(
                      e.request,
                      error: GATTError.writeNotPermitted,
                    );
                    return;
                  }
                  await peripheral.respondWriteRequest(e.request);
                  _frame(c, e.request.value);
                } finally {
                  _pendingWrites--;
                }
              })
              .catchError(_report);
        }, onError: _report),
      );
      if (Platform.isAndroid) {
        _subs.add(
          peripheral.connectionStateChanged.listen((e) {
            if (e.state == ConnectionState.disconnected) {
              _drop('in:${e.central.uuid}');
            }
          }, onError: _report),
        );
      }
      for (final manager in <BluetoothLowEnergyManager>[central, peripheral]) {
        _subs.add(
          manager.stateChanged.listen((e) {
            if (running && e.state != BluetoothLowEnergyState.poweredOn) {
              error = 'Bluetooth indisponible. Réactivez-le puis démarrez le réseau.';
              _background(stop());
            }
          }, onError: _report),
        );
      }
      await peripheral.removeAllServices();
      await peripheral
          .addService(
            GATTService(
              uuid: service,
              isPrimary: true,
              includedServices: [],
              characteristics: [_rx!, _tx!],
            ),
          )
          .timeout(const Duration(seconds: 10));
      if (epoch != _epoch) {
        await peripheral.removeAllServices();
        return;
      }
      await peripheral.startAdvertising(Advertisement(serviceUUIDs: [service]));
      if (epoch != _epoch) {
        await peripheral.stopAdvertising();
        return;
      }
      running = true;
      await _scan(epoch);
      _scanCycle = Timer.periodic(
        const Duration(seconds: 40),
        (_) => _background(_scan(epoch)),
      );
      _heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
        for (final c in _channels.values.toList()) {
          if (DateTime.now().difference(c.lastSeen) >
              const Duration(seconds: 90)) {
            _drop(c.key);
            continue;
          }
          _background(_sendChannel(c, Uint8List.fromList([6])));
        }
      });
    } catch (e) {
      error = '$e';
      await stop();
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> _scan(int epoch) async {
    if (!running || epoch != _epoch || scanning) return;
    _attempts.removeWhere(
      (_, time) => DateTime.now().difference(time) > const Duration(minutes: 2),
    );
    scanning = true;
    try {
      await _central!.startDiscovery(
        serviceUUIDs: [service, UUID.fromString(MeshtasticWire.service)],
      );
    } catch (_) {
      scanning = false;
      rethrow;
    }
    _scanStop = Timer(
      const Duration(seconds: 25),
      () => _background(_stopScan()),
    );
  }

  Future<void> _stopScan() async {
    _scanStop?.cancel();
    if (!scanning) return;
    scanning = false;
    await _central?.stopDiscovery();
  }

  Future<void> _connectNext(int epoch) async {
    if (_connecting || !running || epoch != _epoch) return;
    _connecting = true;
    try {
      while (_candidates.isNotEmpty &&
          running &&
          epoch == _epoch &&
          _channels.values.where((c) => c.peripheral != null).length < 2) {
        final p = _candidates.removeAt(0), id = p.uuid.toString();
        if (_channels.containsKey('out:$id') || _attempts.containsKey(id)) {
          continue;
        }
        _attempts[id] = DateTime.now();
        try {
          await _central!.connect(p).timeout(const Duration(seconds: 12));
          if (!running || epoch != _epoch) {
            await _central!.disconnect(p);
            return;
          }
          if (Platform.isAndroid) {
            try {
              await _central!
                  .requestMTU(p, mtu: 247)
                  .timeout(const Duration(seconds: 5));
            } catch (_) {
              // Keep the negotiated/default MTU when the peer rejects the request.
            }
          }
          final services = await _central!
              .discoverGATT(p)
              .timeout(const Duration(seconds: 10));
          final s = services.firstWhere((s) => s.uuid == service);
          final c = _Channel(
            'out:$id',
            peripheral: p,
            rx: s.characteristics.firstWhere((c) => c.uuid == rxId),
            tx: s.characteristics.firstWhere((c) => c.uuid == txId),
          );
          c.payload = (await _central!.getMaximumWriteLength(
            p,
            type: GATTCharacteristicWriteType.withResponse,
          )).clamp(20, 180);
          if (!running || epoch != _epoch) {
            await _central!.disconnect(p);
            return;
          }
          _channels[c.key] = c;
          await _central!
              .setCharacteristicNotifyState(p, c.tx, state: true)
              .timeout(const Duration(seconds: 8));
          c.ready = true;
          await _sendChannel(c, Uint8List.fromList([1, ...unhex(nodeId)]));
          for (final packet in c.early) {
            _packet(c, packet);
          }
          c.early.clear();
        } catch (_) {
          _drop('out:$id');
          try {
            await _central!.disconnect(p);
          } catch (_) {
            /* No active link. */
          }
        }
      }
    } finally {
      _connecting = false;
    }
  }

  void _frame(_Channel c, Uint8List frame) {
    if (!running || c.closed) return;
    try {
      final packet = c.assembler.add(frame);
      if (packet == null) return;
      if (!c.ready) {
        if (c.early.length < 8) c.early.add(packet);
        return;
      }
      _packet(c, packet);
    } on FormatException {
      /* Invalid radio input is ignored. */
    }
  }

  void _packet(_Channel c, Uint8List packet) {
    if (packet.isEmpty || c.closed || !running) return;
    if (packet[0] == 1 && packet.length == 17) {
      final remote = hex(packet.sublist(1));
      if (remote == nodeId || c.remote != null && c.remote != remote) {
        _drop(c.key);
        return;
      }
      c.lastSeen = DateTime.now();
      if (c.remote == null) {
        c.remote = remote;
        _notify();
      }
    } else if (c.remote != null) {
      c.lastSeen = DateTime.now();
      if (packet[0] == 6) {
        _background(_sendChannel(c, Uint8List.fromList([7])));
      } else if (packet[0] != 7) {
        _arrivals.add(
          MeshArrival(
            MeshPeer(
              'ble:${c.remote}',
              'Voisin ${c.remote!.substring(0, 6)}',
              Bearer.bluetooth,
            ),
            packet,
          ),
        );
      }
    }
  }

  void _drop(String key) {
    final c = _channels.remove(key);
    if (c == null) return;
    c.closed = true;
    c.assembler.clear();
    _notify();
    if (c.peripheral != null) {
      _background(_central!.disconnect(c.peripheral!));
    } else if (Platform.isAndroid && c.central != null) {
      _background(_peripheral!.disconnect(c.central!));
    }
  }

  Future<void> _sendChannel(_Channel c, Uint8List packet) {
    final task = c.queue.then((_) async {
      if (!running || c.closed) throw StateError('Voisin déconnecté.');
      for (final frame in Framing.split(
        packet,
        c.sequence++ & 0xffffffff,
        c.payload,
      )) {
        if (!running || c.closed) throw StateError('Connexion interrompue.');
        if (c.peripheral != null) {
          await _central!
              .writeCharacteristic(
                c.peripheral!,
                c.rx,
                value: frame,
                type: GATTCharacteristicWriteType.withResponse,
              )
              .timeout(const Duration(seconds: 5));
        } else {
          await _peripheral!
              .notifyCharacteristic(c.central!, c.tx, value: frame)
              .timeout(const Duration(seconds: 5));
        }
      }
    });
    c.queue = task.catchError((Object _) {
      _drop(c.key);
    });
    return task;
  }

  @override
  Future<void> send(String peerId, Uint8List bytes) async {
    if (peerId.startsWith('lora:')) {
      if (_radio?.id != peerId) throw StateError('Radio déconnectée.');
      return _radio!.send(bytes);
    }
    final c = _channels.values.firstWhere(
      (c) => 'ble:${c.remote}' == peerId && !c.closed,
    );
    await _sendChannel(c, bytes);
  }

  Future<void> connectRadio(RadioCandidate candidate, {int channel = 0}) async {
    if (!running || radioBusy) return;
    radioBusy = true;
    error = null;
    _notify();
    try {
      await _radio?.close();
      final radio = _radio = _MeshtasticConnection(
        _central!,
        candidate.peripheral,
        channel,
        onChanged: _notify,
        onError: _report,
        onPacket: (bytes) {
          if (_radio?.ready == true) {
            _arrivals.add(
              MeshArrival(
                MeshPeer(_radio!.id, 'Meshtastic', Bearer.lora),
                bytes,
              ),
            );
          }
        },
      );
      await radio.connect();
    } catch (e) {
      _report(e);
      await _radio?.close();
    } finally {
      radioBusy = false;
      _notify();
    }
  }

  Future<void> disconnectRadio() async {
    await _radio?.close();
    _radio = null;
    _notify();
  }

  Future<void> settings() async {
    await _central?.showAppSettings();
  }

  Future<void> stop() async {
    ++_epoch;
    running = false;
    _scanCycle?.cancel();
    _scanStop?.cancel();
    _heartbeat?.cancel();
    Future<void> attempt(Future<void> Function() task) async {
      try {
        await task().timeout(const Duration(seconds: 4));
      } catch (_) {
        /* Radio may be off. */
      }
    }

    await attempt(() async {
      await _radio?.close();
    });
    _radio = null;
    await attempt(_stopScan);
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    final channels = _channels.values.toList();
    _channels.clear();
    for (final c in channels) {
      c.closed = true;
      if (c.peripheral != null) {
        await attempt(() => _central!.disconnect(c.peripheral!));
      } else if (Platform.isAndroid && c.central != null) {
        await attempt(() => _peripheral!.disconnect(c.central!));
      }
    }
    if (_peripheral != null) {
      await attempt(_peripheral!.stopAdvertising);
      await attempt(_peripheral!.removeAllServices);
    }
    _candidates.clear();
    _attempts.clear();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(
      stop().then((_) async {
        await _arrivals.close();
        await _changes.close();
      }),
    );
    super.dispose();
  }
}

final class _MeshtasticConnection {
  _MeshtasticConnection(
    this.manager,
    this.peripheral,
    this.channelIndex, {
    required this.onChanged,
    required this.onError,
    required this.onPacket,
  }) : config = RadioConfiguration(
         ByteData.sublistView(secureBytes(4)).getUint32(0) | 1,
         channelIndex,
       );
  final CentralManager manager;
  final Peripheral peripheral;
  final int channelIndex;
  final RadioConfiguration config;
  final void Function() onChanged;
  final void Function(Object) onError;
  final void Function(Uint8List) onPacket;
  final LoRaFraming framing = LoRaFraming();
  GATTCharacteristic? _from, _to, _num;
  Timer? _poll;
  bool ready = false, _closed = false, _draining = false;
  final List<Uint8List> _earlyPackets = [];
  String status = 'Lecture de la configuration…';
  int _maxWrite = 20;
  String get id => 'lora:${peripheral.uuid}';

  Future<void> connect() async {
    await manager.connect(peripheral).timeout(const Duration(seconds: 15));
    if (_closed) {
      await manager.disconnect(peripheral);
      return;
    }
    if (Platform.isAndroid) {
      try {
        await manager
            .requestMTU(peripheral, mtu: 517)
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        /* Check the actual write limit before sending. */
      }
    }
    final services = await manager
        .discoverGATT(peripheral)
        .timeout(const Duration(seconds: 12));
    if (_closed) {
      await manager.disconnect(peripheral);
      return;
    }
    final service = services.firstWhere(
      (s) => s.uuid == UUID.fromString(MeshtasticWire.service),
    );
    GATTCharacteristic find(String id) => service.characteristics.firstWhere(
      (c) => c.uuid == UUID.fromString(id),
    );
    _from = find(MeshtasticWire.fromRadio);
    _to = find(MeshtasticWire.toRadio);
    _num = find(MeshtasticWire.fromNum);
    _maxWrite = await manager.getMaximumWriteLength(
      peripheral,
      type: GATTCharacteristicWriteType.withResponse,
    );
    if (_closed) return;
    if (_maxWrite < 240) {
      throw StateError('MTU du boîtier insuffisant. Reconnectez le boîtier.');
    }
    await manager.setCharacteristicNotifyState(peripheral, _num!, state: true);
    if (_closed) return;
    await manager.writeCharacteristic(
      peripheral,
      _to!,
      value: MeshtasticWire.requestConfig(config.nonce),
      type: GATTCharacteristicWriteType.withResponse,
    );
    _poll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _backgroundDrain(),
    );
    for (var n = 0; n < 40 && !_closed && !config.completed; n++) {
      await drain();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (_closed) return;
    if (!config.safe) {
      throw StateError(
        'Configuration LoRa refusée : vérifier le canal, désactiver MQTT et '
        'les passerelles uplink/downlink dans l’application Meshtastic, puis reconnecter.',
      );
    }
    ready = true;
    status = 'Meshtastic connecté · canal $channelIndex · MQTT local désactivé';
    for (final packet in _earlyPackets) {
      onPacket(packet);
    }
    _earlyPackets.clear();
    onChanged();
  }

  void _backgroundDrain() => unawaited(
    drain().catchError((Object e) {
      lost();
      onError(e);
    }),
  );
  void notified(GATTCharacteristic characteristic) {
    if (characteristic.uuid == _num?.uuid) _backgroundDrain();
  }

  Future<void> drain() async {
    if (_draining || _closed || _from == null) return;
    _draining = true;
    try {
      for (var n = 0; n < 128 && !_closed; n++) {
        final raw = await manager
            .readCharacteristic(peripheral, _from!)
            .timeout(const Duration(seconds: 5));
        if (raw.isEmpty) break;
        final from = Proto.decode(raw);
        config.read(from);
        if (ready && !config.safe) {
          lost();
          throw StateError('La configuration radio a changé. Reconnectez-la.');
        }
        if (!from.has(2)) continue;
        final mesh = from.nested(2), data = from.nested(2).nested(4);
        if (mesh.number(14) != 0 ||
            mesh.number(3) != channelIndex ||
            data.number(1) != 256 ||
            mesh.number(1) == config.ownNode) {
          continue;
        }
        final packet = framing.add(mesh.number(1), data.bytes(2));
        if (packet != null) {
          if (ready) {
            onPacket(packet);
          } else if (_earlyPackets.length < 16) {
            _earlyPackets.add(packet);
          }
        }
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> send(Uint8List bytes) async {
    if (!ready || _closed || !config.safe) throw StateError('Radio non prête.');
    final frames = LoRaFraming.split(bytes);
    for (var i = 0; i < frames.length; i++) {
      if (!ready || _closed) throw StateError('Radio déconnectée.');
      final packet = MeshtasticWire.transmit(
        frames[i],
        channel: channelIndex,
        packetId: ByteData.sublistView(secureBytes(4)).getUint32(0) | 1,
      );
      if (packet.length > min(512, _maxWrite)) {
        throw StateError('MTU LoRa insuffisant.');
      }
      await manager
          .writeCharacteristic(
            peripheral,
            _to!,
            value: packet,
            type: GATTCharacteristicWriteType.withResponse,
          )
          .timeout(const Duration(seconds: 8));
      if (i != frames.length - 1) {
        await Future<void>.delayed(const Duration(seconds: 5));
      }
    }
  }

  void lost() {
    ready = false;
    status = 'Radio déconnectée';
    _poll?.cancel();
    onChanged();
  }

  Future<void> close() async {
    _closed = true;
    lost();
    try {
      await manager.disconnect(peripheral).timeout(const Duration(seconds: 3));
    } catch (_) {
      /* Already disconnected. */
    }
  }
}
