class MenuNode {
  final String label;
  final String? cmd;
  final List<String> path; // full path from root, used by /run
  final String? prompt;
  final bool confirm;
  final Map<String, MenuNode> children;

  const MenuNode({
    required this.label,
    required this.path,
    this.cmd,
    this.prompt,
    this.confirm = false,
    this.children = const {},
  });

  bool get isSubmenu => cmd == null && children.isNotEmpty;

  /// Recursively parses a config.json map into MenuNodes.
  /// basePath is the list of ancestor labels used to build the path field.
  static Map<String, MenuNode> parseMap(
    Map<String, dynamic> json, {
    List<String> basePath = const [],
  }) {
    final result = <String, MenuNode>{};

    for (final entry in json.entries) {
      final key = entry.key;
      if (key.startsWith('::')) continue; // metadata key, skip

      final val     = entry.value;
      final nodePath = [...basePath, key];

      if (val is String) {
        result[key] = MenuNode(label: key, path: nodePath, cmd: val);
      } else if (val is Map<String, dynamic>) {
        final hidden  = val['::hidden']  as bool? ?? false;
        if (hidden) continue;

        final cmd     = val['::cmd']     as String?;
        final prompt  = val['::prompt']  as String?;
        final confirm = val['::confirm'] as bool? ?? false;

        if (cmd != null) {
          result[key] = MenuNode(
            label: key, path: nodePath, cmd: cmd, confirm: confirm,
          );
        } else {
          result[key] = MenuNode(
            label: key, path: nodePath,
            prompt: prompt, confirm: confirm,
            children: parseMap(val, basePath: nodePath),
          );
        }
      }
    }

    return result;
  }
}
