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

    // First run: no token → go to settings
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

    // mDNS discovery
    setState(() => _status = 'Cerco il PC sulla LAN...');
    final found = await DiscoveryService.discover();

    if (found != null) {
      // Save the discovered IP (token stays the same)
      await PcService.saveSettings(
        ip:    found.ip,
        port:  found.port,
        token: settings['token']!,
      );
      setState(() => _status = 'PC trovato (${found.ip})\nCarico il menu...');
    } else {
      // Fall back to manually saved IP
      if (settings['ip'] == null || settings['ip']!.isEmpty) {
        setState(() {
          _loading = false;
          _error   = true;
          _status  = 'PC non trovato sulla rete.\n\n'
              'Assicurati che:\n'
              '• Il PC sia acceso e connesso allo stesso WiFi\n'
              '• Il daemon rofi-bridge sia in esecuzione\n'
              '  (systemctl --user status rofi-bridge)\n\n'
              'Oppure inserisci l\'IP manualmente in Impostazioni.';
        });
        return;
      }
      setState(() => _status = 'mDNS non risponde, uso IP salvato...');
    }

    // Fetch menu
    final nodes = await PcService.fetchConfig();
    if (nodes == null) {
      setState(() {
        _loading = false;
        _error   = true;
        _status  = 'Impossibile raggiungere il PC.\n\n'
            'Controlla che il token sia corretto e il\ndaemon sia in esecuzione.';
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
                  label: const Text('Riprova'),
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
                  label: const Text('Impostazioni'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
