import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/menu_node.dart';

class PcService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _timeout = Duration(seconds: 5);

  static Future<void> saveSettings({
    required String ip,
    required int port,
    required String token,
  }) async {
    await _storage.write(key: 'pc_ip',    value: ip);
    await _storage.write(key: 'pc_port',  value: port.toString());
    await _storage.write(key: 'pc_token', value: token);
  }

  static Future<Map<String, String?>> loadSettings() async {
    return {
      'ip':    await _storage.read(key: 'pc_ip'),
      'port':  await _storage.read(key: 'pc_port'),
      'token': await _storage.read(key: 'pc_token'),
    };
  }

  static Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'pc_token') ?? '';
    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  static Future<Uri?> _uri(String endpoint) async {
    final ip   = await _storage.read(key: 'pc_ip');
    final port = await _storage.read(key: 'pc_port') ?? '7070';
    if (ip == null || ip.isEmpty) return null;
    return Uri.parse('http://$ip:$port$endpoint');
  }

  /// Fetches config.json from the PC and returns the parsed menu tree.
  /// Returns null on error or if PC is unreachable.
  static Future<Map<String, MenuNode>?> fetchConfig() async {
    final uri = await _uri('/config');
    if (uri == null) return null;
    try {
      final resp = await http
          .get(uri, headers: await _headers())
          .timeout(_timeout);
      if (resp.statusCode != 200) return null;
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      return MenuNode.parseMap(json);
    } catch (_) {
      return null;
    }
  }

  /// Sends a run request for the given menu path.
  /// Returns true if the PC accepted and executed the command.
  static Future<bool> run(List<String> path) async {
    final uri = await _uri('/run');
    if (uri == null) return false;
    try {
      final resp = await http
          .post(uri, headers: await _headers(), body: jsonEncode({'path': path}))
          .timeout(_timeout);
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
