import 'package:flutter/material.dart';
import '../models/menu_node.dart';
import '../services/pc_service.dart';

class MenuScreen extends StatelessWidget {
  final Map<String, MenuNode> nodes;
  final String title;

  const MenuScreen({super.key, required this.nodes, required this.title});

  Future<void> _execute(BuildContext ctx, MenuNode node) async {
    if (node.confirm) {
      final ok = await showDialog<bool>(
        context: ctx,
        builder: (_) => AlertDialog(
          title: Text(node.label),
          content: const Text('Eseguire questa azione?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Esegui'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    final ok = await PcService.run(node.path);

    if (ctx.mounted) {
      ScaffoldMessenger.of(ctx).showSnackBar(
        SnackBar(
          content: Text(ok ? '✓  ${node.label}' : '✗  Errore — PC non raggiungibile?'),
          duration: const Duration(seconds: 2),
          backgroundColor: ok ? Colors.green[800] : Colors.red[800],
        ),
      );
    }
  }

  void _onTap(BuildContext ctx, MenuNode node) {
    if (node.isSubmenu) {
      Navigator.push(
        ctx,
        MaterialPageRoute(
          builder: (_) => MenuScreen(
            nodes: node.children,
            title: node.prompt ?? node.label,
          ),
        ),
      );
    } else {
      _execute(ctx, node);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = nodes.values.toList();

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView.separated(
        itemCount: items.length,
        separatorBuilder: (_, __) => const Divider(height: 1, indent: 16),
        itemBuilder: (ctx, i) {
          final node = items[i];
          return ListTile(
            title: Text(node.label, style: const TextStyle(fontSize: 16)),
            trailing: node.isSubmenu
                ? const Icon(Icons.chevron_right)
                : Icon(Icons.play_arrow_rounded,
                    size: 20, color: Colors.white.withOpacity(0.3)),
            onTap: () => _onTap(ctx, node),
          );
        },
      ),
    );
  }
}
