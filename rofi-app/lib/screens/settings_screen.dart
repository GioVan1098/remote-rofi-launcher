import 'package:flutter/material.dart';
import '../services/pc_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _tokenCtrl = TextEditingController();
  final _ipCtrl    = TextEditingController();
  final _portCtrl  = TextEditingController(text: '7070');
  bool _tokenVisible = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await PcService.loadSettings();
    setState(() {
      _tokenCtrl.text = s['token'] ?? '';
      _ipCtrl.text    = s['ip']    ?? '';
      _portCtrl.text  = s['port']  ?? '7070';
    });
  }

  Future<void> _save() async {
    final token = _tokenCtrl.text.trim();
    final ip    = _ipCtrl.text.trim();
    final port  = int.tryParse(_portCtrl.text.trim()) ?? 7070;

    if (token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Il token non può essere vuoto.')),
      );
      return;
    }

    await PcService.saveSettings(ip: ip, port: port, token: token);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Salvato.'), duration: Duration(seconds: 2)),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Impostazioni')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Token',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'Deve corrispondere al token in config.toml sul PC.\n'
              'Trovi il token eseguendo: cat ~/.config/rofi-bridge/config.toml',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _tokenCtrl,
              obscureText: !_tokenVisible,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.key),
                hintText: 'Bearer token',
                suffixIcon: IconButton(
                  icon: Icon(_tokenVisible ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _tokenVisible = !_tokenVisible),
                ),
              ),
            ),

            const SizedBox(height: 24),
            const Text(
              'IP manuale (opzionale)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'Lascia vuoto: l\'app cerca il PC automaticamente via mDNS.\n'
              'Compila solo se mDNS non funziona sulla tua rete.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _ipCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.computer),
                hintText: '192.168.1.100',
              ),
            ),

            const SizedBox(height: 16),
            TextField(
              controller: _portCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Porta',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.lan),
              ),
            ),

            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('Salva'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _ipCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }
}
