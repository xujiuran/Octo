enum CommandCategory {
  blog('博客'),
  docker('Docker'),
  proxy('代理'),
  ai('AI'),
  system('系统'),
  custom('自定义');

  const CommandCategory(this.label);
  final String label;
}

enum CommandOutputMode {
  stream('实时输出'),
  badge('状态徽章'),
  silent('静默提示');

  const CommandOutputMode(this.label);
  final String label;
}

class CommandVariable {
  const CommandVariable({
    required this.name,
    this.defaultValue = '',
  });

  final String name;
  final String defaultValue;
}

class QuickCommand {
  const QuickCommand({
    required this.id,
    required this.title,
    required this.command,
    this.description = '',
    this.category = CommandCategory.custom,
    this.outputMode = CommandOutputMode.stream,
    this.workingDir,
    this.confirmBeforeRun = false,
    this.hostId,
    this.pinned = false,
  });

  final String id;
  final String title;
  final String command;
  final String description;
  final CommandCategory category;
  final CommandOutputMode outputMode;
  final String? workingDir;
  final bool confirmBeforeRun;

  /// Null means available for all hosts; otherwise scoped to a specific host.
  final String? hostId;
  final bool pinned;

  static final RegExp _varPattern = RegExp(r'\{\{\s*([^}:]+?)(?::([^}]*))?\s*\}\}');

  /// Extracts template variables from both [workingDir] and [command],
  /// such as `{{container:nginx}}` or `{{branch}}`.
  List<CommandVariable> extractVariables() {
    final seen = <String>{};
    final result = <CommandVariable>[];
    final combined = '${workingDir ?? ''}\n$command';
    for (final match in _varPattern.allMatches(combined)) {
      final name = match.group(1)!.trim();
      if (seen.add(name)) {
        result.add(
          CommandVariable(
            name: name,
            defaultValue: (match.group(2) ?? '').trim(),
          ),
        );
      }
    }
    return result;
  }

  /// Renders the final shell command with optional working directory prefix.
  String render(Map<String, String> values) {
    String replaceVars(String input) => input.replaceAllMapped(_varPattern, (m) {
          final name = m.group(1)!.trim();
          final fallback = (m.group(2) ?? '').trim();
          return values[name] ?? fallback;
        });

    final renderedCmd = replaceVars(command);
    final dir = workingDir != null ? replaceVars(workingDir!).trim() : null;
    if (dir != null && dir.isNotEmpty) {
      final escapedDir = dir.replaceAll("'", "'\\''");
      return "cd '$escapedDir' && $renderedCmd";
    }
    return renderedCmd;
  }

  QuickCommand copyWith({
    String? id,
    String? title,
    String? command,
    String? description,
    CommandCategory? category,
    CommandOutputMode? outputMode,
    String? workingDir,
    bool? confirmBeforeRun,
    String? hostId,
    bool? pinned,
  }) {
    return QuickCommand(
      id: id ?? this.id,
      title: title ?? this.title,
      command: command ?? this.command,
      description: description ?? this.description,
      category: category ?? this.category,
      outputMode: outputMode ?? this.outputMode,
      workingDir: workingDir ?? this.workingDir,
      confirmBeforeRun: confirmBeforeRun ?? this.confirmBeforeRun,
      hostId: hostId ?? this.hostId,
      pinned: pinned ?? this.pinned,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'command': command,
        'description': description,
        'category': category.name,
        'outputMode': outputMode.name,
        if (workingDir != null && workingDir!.isNotEmpty)
          'workingDir': workingDir,
        'confirmBeforeRun': confirmBeforeRun,
        if (hostId != null) 'hostId': hostId,
        'pinned': pinned,
      };

  factory QuickCommand.fromJson(Map<String, dynamic> json) {
    return QuickCommand(
      id: json['id'] as String,
      title: json['title'] as String,
      command: json['command'] as String,
      description: json['description'] as String? ?? '',
      category: CommandCategory.values.firstWhere(
        (e) => e.name == json['category'],
        orElse: () => CommandCategory.custom,
      ),
      outputMode: CommandOutputMode.values.firstWhere(
        (e) => e.name == json['outputMode'],
        orElse: () => CommandOutputMode.stream,
      ),
      workingDir: json['workingDir'] as String?,
      confirmBeforeRun: json['confirmBeforeRun'] as bool? ?? false,
      hostId: json['hostId'] as String?,
      pinned: json['pinned'] as bool? ?? false,
    );
  }
}
