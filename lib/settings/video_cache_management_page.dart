import 'package:flutter/material.dart';

import '../i18n/translations.g.dart';
import '../src/rust/api/cache_api.dart';

/// List, inspect and delete cached rendered videos.
class VideoCacheManagementPage extends StatefulWidget {
  const VideoCacheManagementPage({super.key});

  static const route = '/video-cache';

  @override
  State<VideoCacheManagementPage> createState() =>
      _VideoCacheManagementPageState();
}

class _VideoCacheManagementPageState extends State<VideoCacheManagementPage> {
  CacheStatsInfo? _stats;
  List<CacheEntryInfo> _entries = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stats = await cacheStats();
      final entries = await cacheList();
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _delete(CacheEntryInfo entry) async {
    try {
      await cacheDelete(keyId: entry.keyId, height: entry.height);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t.videoCache.clearAll),
        content: Text(context.t.videoCache.clearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.t.common.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await cacheClear();
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final used = stats == null ? '—' : _bytes(stats.totalBytes.toInt());
    final limit = stats == null || stats.maxBytes == BigInt.zero
        ? context.t.videoCache.unlimited
        : _bytes(stats.maxBytes.toInt());
    final count = stats?.fileCount.toInt() ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t.videoCache.manage),
        actions: [
          IconButton(
            tooltip: context.t.common.refresh,
            onPressed: _loading ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
          if (_entries.isNotEmpty)
            TextButton(
              onPressed: _clearAll,
              child: Text(context.t.videoCache.clearAll),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: _error != null
            ? ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              )
            : ListView(
                children: [
                  ListTile(
                    leading: const Icon(Icons.storage),
                    title: Text('${context.t.videoCache.used}: $used / $limit'),
                    subtitle: Text('$count ${context.t.videoCache.items}'),
                  ),
                  const Divider(height: 1),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        children: [
                          const Icon(Icons.video_library_outlined, size: 48),
                          const SizedBox(height: 12),
                          Text(
                            context.t.videoCache.empty,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.t.videoCache.emptyHint,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    )
                  else
                    for (final entry in _entries) _tile(context, entry),
                ],
              ),
      ),
    );
  }

  Widget _tile(BuildContext context, CacheEntryInfo entry) {
    final bits = <String>[
      '${entry.height}p',
      entry.codec.toUpperCase(),
      _bytes(entry.sizeBytes.toInt()),
      _date(entry.createdMs.toInt()),
      if (entry.prefix) context.t.videoCache.prefix,
      if (entry.partial) context.t.videoCache.partial,
    ];
    return ListTile(
      leading: Icon(
        entry.prefix ? Icons.movie_filter_outlined : Icons.movie_outlined,
      ),
      title: Text(
        entry.title.isEmpty ? entry.sourcePath.split('/').last : entry.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(bits.join(' · ')),
      trailing: IconButton(
        tooltip: context.t.videoCache.delete,
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _delete(entry),
      ),
    );
  }

  static String _date(int ms) {
    if (ms <= 0) return '—';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  static String _bytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit += 1;
    }
    return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }
}
