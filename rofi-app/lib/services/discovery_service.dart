import 'dart:async';
import 'dart:io';
import 'package:nsd/nsd.dart';

class DiscoveryResult {
  final String ip;
  final int port;
  const DiscoveryResult(this.ip, this.port);
}

class DiscoveryService {
  static const _serviceType = '_rofi-bridge._tcp';

  /// Searches for rofi-bridge on the LAN using Android NsdManager (reliable on Samsung/One UI).
  /// Returns the first result found within [timeout], or null if not found.
  ///
  /// nsd 4.x: autoResolve=true (default) + ipLookupType=v4 fills addresses
  /// automatically — no manual resolve() call needed.
  static Future<DiscoveryResult?> discover({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    Discovery? discovery;
    final completer = Completer<DiscoveryResult?>();

    Timer(timeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });

    try {
      discovery = await startDiscovery(
        _serviceType,
        ipLookupType: IpLookupType.v4,
      );

      discovery.addListener(() {
        if (completer.isCompleted) return;

        for (final service in discovery!.services) {
          final port      = service.port;
          final addresses = service.addresses;

          if (port == null || addresses == null || addresses.isEmpty) continue;

          final addr = addresses.firstWhere(
            (a) => a.type == InternetAddressType.IPv4,
            orElse: () => addresses.first,
          );

          if (!completer.isCompleted) {
            completer.complete(DiscoveryResult(addr.address, port));
          }
          return;
        }
      });

      return await completer.future;
    } catch (_) {
      return null;
    } finally {
      if (discovery != null) {
        await stopDiscovery(discovery).catchError((_) {});
      }
    }
  }
}
