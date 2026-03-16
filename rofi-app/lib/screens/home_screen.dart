import 'package:flutter/material.dart';
import '../services/discovery_service.dart';
import '../services/pc_service.dart';
import '../models/menu_node.dart';
import 'menu_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _status = '';
  bool _loading  = true;
  bool _error    = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() { _loading = true; _error = false; _status = ''; });

    final settings = await PcService.loadSettings();
    if (settings['token'] == null || settings['token']!.isEmpty) {
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      );
      _start();
      return;
    }

    setState(() => _status = 'Searching for PC on LAN...');
    final found = await DiscoveryService.discover();

    if (found != null) {
      await PcService.saveSettings(
        ip:    found.ip,
        port:  found.port,
        token: settings['token']!,
      );
      setState(() => _status = 'PC found (${found.ip})\nLoading menu...');
    } else {
      if (settings['ip'] == null || settings['ip']!.isEmpty) {
        setState(() {
          _loading = false;
          _error   = true;
          _status  = 'PC not found on the network.\n\n'
              'Make sure:\n'
              '• The PC is on and connected to the same Wi-Fi\n'
              '• The rofi-bridge daemon is running\n'
              '  (systemctl --user status rofi-bridge)\n\n'
              'Or enter the IP manually in Settings.';
        });
        return;
      }
      setState(() => _status = 'mDNS not found, using saved IP...');
    }

    final nodes = await PcService.fetchConfig();
    if (nodes == null) {
      setState(() {
        _loading = false;
        _error   = true;
        _status  = 'Could not reach the PC.\n\n'
            'Check that the token is correct and the\ndaemon is running.';
      });
      return;
    }

    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => MenuScreen(nodes: nodes, title: 'Menu'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rofi Remote'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
              _start();
            },
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_loading)
                const CircularProgressIndicator()
              else if (_error)
                const Icon(Icons.wifi_off_rounded, size: 64, color: Colors.red),

              const SizedBox(height: 24),

              Text(
                _status,
                style: const TextStyle(fontSize: 14, height: 1.6),
                textAlign: TextAlign.center,
              ),

              if (_error) ...[
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _start,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    );
                    _start();
                  },
                  icon: const Icon(Icons.settings),
                  label: const Text('Settings'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
