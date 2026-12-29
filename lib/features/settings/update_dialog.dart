import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/services/update_service.dart';
import '../../core/theme/app_theme.dart';

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.release});

  final ReleaseInfo release;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _downloading = false;
  bool _installing = false;
  double _progress = 0;
  String? _statusText;
  String? _error;

  Future<void> _downloadAndInstall() async {
    final asset = widget.release.matchedAsset;
    if (asset == null) {
      await UpdateService.openPathOrUrl(widget.release.htmlUrl);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() {
      _downloading = true;
      _installing = false;
      _progress = 0;
      _error = null;
      _statusText = '正在下载 ${asset.name}';
    });

    try {
      final path = await UpdateService.downloadAsset(
        asset,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _installing = true;
        _statusText = Platform.isMacOS
            ? '下载完成，正在自动安装并重启应用...'
            : '下载完成，正在关闭应用并打开安装包...';
      });
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await UpdateService.installAndRelaunch(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _installing = false;
        _error = '下载失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final asset = widget.release.matchedAsset;
    final sizeLabel = asset != null && asset.sizeBytes > 0
        ? UpdateService.formatSize(asset.sizeBytes)
        : '';
    final parsedNotes = _ParsedReleaseNotes.parse(widget.release.notes);
    final busy = _downloading || _installing;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.border),
      ),
      child: SizedBox(
        width: 470,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with App icon + version arrow pill
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 15, 10, 13),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 34,
                      height: 34,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '发现新版本',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: p.accentSoft,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: p.accent.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Text(
                                'v${UpdateService.currentVersion} → v${widget.release.version}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          asset != null
                              ? '${asset.name}${sizeLabel.isNotEmpty ? " · $sizeLabel" : ""}'
                              : '可前往 GitHub Releases 页面下载',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: busy ? null : () => Navigator.of(context).pop(),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close, size: 17, color: p.textMuted),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),

            // Body: Cleaned release notes + progress
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '更新内容',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 200),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.canvas,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.border),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (parsedNotes.items.isEmpty)
                            Text(
                              '包含最新功能优化与问题修复，点击下方查看完整变更记录。',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: p.textSecondary,
                              ),
                            )
                          else
                            for (var i = 0;
                                i < parsedNotes.items.length;
                                i++) ...[
                              if (i > 0) const SizedBox(height: 5),
                              _NoteLineRow(item: parsedNotes.items[i]),
                            ],
                          if (parsedNotes.changelogUrl != null) ...[
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () => UpdateService.openPathOrUrl(
                                parsedNotes.changelogUrl!,
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.open_in_new,
                                      size: 12.5,
                                      color: p.accent,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '查看完整变更对比 (Full Changelog)',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                        color: p.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (busy || _statusText != null || _error != null) ...[
                    const SizedBox(height: 12),
                    if (_downloading || _installing) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _statusText ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                          if (_downloading && _progress > 0)
                            Text(
                              '${(100 * _progress).toStringAsFixed(0)}%',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: p.accent,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: _installing
                              ? null
                              : (_progress > 0 ? _progress : null),
                          minHeight: 4.5,
                          backgroundColor: p.surfaceSubtle,
                          color: p.accent,
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _error!,
                        style: TextStyle(fontSize: 11.5, color: p.danger),
                      ),
                    ],
                  ],
                ],
              ),
            ),

            // Footer
            Divider(height: 1, color: p.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: () =>
                        UpdateService.openPathOrUrl(widget.release.htmlUrl),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    icon: const Icon(Icons.open_in_new, size: 13.5),
                    label: const Text('GitHub 查看', style: TextStyle(fontSize: 12)),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: busy ? null : () => Navigator.of(context).pop(),
                    child: const Text('稍后'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: busy ? null : _downloadAndInstall,
                    icon: busy
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download_rounded, size: 15),
                    label: Text(
                      _installing
                          ? '正在安装...'
                          : _downloading
                              ? '下载中...'
                              : asset != null
                                  ? (Platform.isMacOS ? '下载并自动更新' : '下载并安装')
                                  : '前往下载',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteLine {
  const _NoteLine({
    required this.text,
    this.isHeading = false,
    this.isBullet = false,
  });

  final String text;
  final bool isHeading;
  final bool isBullet;
}

class _ParsedReleaseNotes {
  const _ParsedReleaseNotes({
    required this.items,
    this.changelogUrl,
  });

  final List<_NoteLine> items;
  final String? changelogUrl;

  static _ParsedReleaseNotes parse(String raw) {
    final items = <_NoteLine>[];
    final seen = <String>{};
    String? changelogUrl;

    final urlRegex = RegExp(r'https?://\S+');

    for (final rawLine in raw.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      // Extract Full Changelog link separately and deduplicate.
      if (trimmed.toLowerCase().contains('full changelog')) {
        final match = urlRegex.firstMatch(trimmed);
        if (match != null) {
          changelogUrl ??= match.group(0);
        }
        continue;
      }

      if (trimmed == '暂无更新说明') continue;

      final isHeading = trimmed.startsWith('#');
      final isBullet =
          trimmed.startsWith('- ') || trimmed.startsWith('* ') || trimmed.startsWith('• ');

      var cleaned = trimmed
          .replaceFirst(RegExp(r'^#{1,6}\s*'), '')
          .replaceFirst(RegExp(r'^[-*•]\s*'), '')
          .replaceAll('**', '')
          .replaceAll('`', '')
          .trim();

      if (cleaned.isEmpty || !seen.add(cleaned)) continue;
      items.add(
        _NoteLine(
          text: cleaned,
          isHeading: isHeading,
          isBullet: isBullet,
        ),
      );
    }

    return _ParsedReleaseNotes(items: items, changelogUrl: changelogUrl);
  }
}

class _NoteLineRow extends StatelessWidget {
  const _NoteLineRow({required this.item});

  final _NoteLine item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (item.isHeading) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 2),
        child: Text(
          item.text,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
      );
    }
    if (item.isBullet) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 7),
            child: Container(
              width: 4.5,
              height: 4.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.accent,
              ),
            ),
          ),
          Expanded(
            child: Text(
              item.text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      );
    }
    return Text(
      item.text,
      style: TextStyle(
        fontSize: 12.5,
        height: 1.45,
        color: p.textSecondary,
      ),
    );
  }
}
