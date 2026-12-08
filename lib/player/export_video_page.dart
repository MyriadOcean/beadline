import 'dart:typed_data';
import '../src/rust/api/display_api.dart';
import 'package:irondash_engine_context/irondash_engine_context.dart';
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import 'export_view_model.dart';

/// Export the current song as a video with the lyric layer burned in.
///
/// Preview is a real render (the chosen config for ~10 s from the playhead),
/// not a mock: it exercises the encoder and the container, so a configuration
/// that cannot work fails here instead of after a full-song export.
class ExportVideoPage extends ConsumerStatefulWidget {
  const ExportVideoPage({super.key, this.unit});

  /// The song to export. Without one the page exports the playing song.
  final SongUnit? unit;

  static const route = '/export-video';

  @override
  ConsumerState<ExportVideoPage> createState() => _ExportVideoPageState();
}

class _ExportVideoPageState extends ConsumerState<ExportVideoPage> {
  DisplaySession? _display;
  int? _textureId;
  int _openedSession = -1;
  bool _startingDisplay = false;
  /// Thumb position while the user drags. The producer is only restarted on
  /// release — every intermediate value would be a full stop/start of the
  /// pipeline, which is what made scrubbing feel like minutes.
  double? _dragValue;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final vm = ref.read(exportViewModelProvider.notifier);
      await vm.prepare(unit: widget.unit);
      if (mounted) await vm.startPreview();
    });
  }

  @override
  void dispose() {
    // Stop the producer before the route is torn down; disposing the widget
    // alone left the pipeline running on Android.
    _openedSession = -1;
    final display = _display;
    _display = null;
    _textureId = null;
    if (display != null) displayStop(session: display);
    unawaited(ref.read(exportViewModelProvider.notifier).stopPreview());
    super.dispose();
  }

  Future<void> _save(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final target = await FilePicker.saveFile(
        dialogTitle: t.export.save,
        fileName: path.split('/').last,
        bytes: bytes,
      );
      if (target == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${t.export.savedTo}: ${target.path}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${t.export.failed}: $e')),
      );
    }
  }

  /// Start the picture producer behind the texture. The pixels come from the
  /// same compositor the cast and export burn in, so the preview is the file.
  Future<void> _startDisplay(ExportUiState state) async {
    _startingDisplay = true;
    try {
      final handle = await EngineContext.instance.getEngineHandle();
      final display = displayStart(
        engineHandle: handle,
        source: state.sourcePath!,
        doc: state.previewLyrics!,
        fontData: Uint8List.fromList(
          ref.read(exportViewModelProvider.notifier).fontData,
        ),
        lyricOffsetMs: state.lyricOffsetMs,
        videoOffsetMs: state.videoOffsetMs,
        startMs: state.previewStartMs,
      );
      final id = displayTextureId(session: display);
      if (!mounted) {
        displayStop(session: display);
        return;
      }
      setState(() {
        _display = display;
        _textureId = id;
      });
    } catch (e) {
      debugPrint('[export] display preview failed: $e');
    } finally {
      _startingDisplay = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(exportViewModelProvider);
    final vm = ref.read(exportViewModelProvider.notifier);
    // The page plays the producer's own output: the lyrics are burned in and
    // the chosen audio is muxed, so what is on screen is the cast/export
    // picture, not an approximation of it.
    final session = state.previewSession;
    if (state.previewLyrics != null &&
        state.sourcePath != null &&
        session != _openedSession &&
        !_startingDisplay) {
      _openedSession = session;
      unawaited(_startDisplay(state));
    }

    return Scaffold(
      appBar: AppBar(title: Text(t.export.title)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(8),
              ),
              child: _preview(state),
            ),
          ),
          if (state.previewError != null) _error(state.previewError!),
          _transport(),
          const SizedBox(height: 16),
          if (state.unavailableReason != null) _error(state.unavailableReason!),
          if (state.displayOptions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(t.export.videoSource,
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            DropdownButton<String>(
              isExpanded: true,
              value: state.displaySourceId,
              onChanged: state.busy
                  ? null
                  : (id) {
                      if (id != null) vm.setDisplaySource(id);
                    },
              items: [
                for (final s in state.displayOptions)
                  DropdownMenuItem(
                    value: s.id,
                    child: Text(_sourceLabel(s), overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (state.audioOptions.isNotEmpty) ...[
            Text(t.export.audioSource,
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            DropdownButton<String?>(
              isExpanded: true,
              value: state.audioSourceId,
              onChanged: state.busy ? null : vm.setAudioSource,
              items: [
                DropdownMenuItem(value: null, child: Text(t.export.originalAudio)),
                for (final s in state.audioOptions)
                  DropdownMenuItem(
                    value: s.id,
                    child: Text(_sourceLabel(s), overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (state.hoverOptions.isNotEmpty) ...[
            Text(t.export.lyricSource,
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            DropdownButton<String>(
              isExpanded: true,
              value: state.hoverSourceId,
              onChanged: state.busy
                  ? null
                  : (id) {
                      if (id != null) vm.setHoverSource(id);
                    },
              items: [
                for (final s in state.hoverOptions)
                  DropdownMenuItem(
                    value: s.id,
                    child: Text(_sourceLabel(s), overflow: TextOverflow.ellipsis),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (state.unavailableReason == null) ...[
            Text(t.export.resolution, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final h in [null, 1080, 720, 480])
                  ChoiceChip(
                    label: Text(h == null ? t.export.sourceSize : '${h}p'),
                    selected: state.height == h,
                    onSelected: state.busy ? null : (_) => vm.setHeight(h),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(t.export.quality, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final q in const [(4_000_000, '4 Mbps'), (8_000_000, '8 Mbps'), (12_000_000, '12 Mbps')])
                  ChoiceChip(
                    label: Text(q.$2),
                    selected: state.bitrateBps == q.$1,
                    onSelected: state.busy ? null : (_) => vm.setBitrate(q.$1),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(t.export.encoder, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final (code, label) in [
                  (0, t.export.encoderAuto),
                  (1, t.export.encoderSoftware),
                  (2, t.export.encoderHardware),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: state.hwEncode == code,
                    onSelected:
                        state.busy ? null : (_) => vm.setHwEncode(code),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              t.export.codec,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(t.export.codecAvc),
                  selected: state.cacheCodec != 'av1',
                  onSelected: state.busy
                      ? null
                      : (_) => vm.setCacheCodec('avc'),
                ),
                ChoiceChip(
                  label: Text(t.export.codecAv1),
                  selected: false,
                  onSelected: null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.video_library_outlined),
              title: Text(t.export.saveToCache),
              value: state.cacheToVideo,
              onChanged: state.busy ? null : vm.setCacheToVideo,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: state.busy ? null : vm.cacheVideo,
                icon: const Icon(Icons.bolt),
                label: Text(t.export.cacheThisSong),
              ),
            ),
            if (state.cacheHit) ...[
              const SizedBox(height: 8),
              Chip(
                avatar: const Icon(Icons.bolt, size: 16),
                label: Text(t.export.fromCache),
              ),
            ],
            const SizedBox(height: 24),
            if (state.busy) ...[
              LinearProgressIndicator(value: state.progress == 0 ? null : state.progress),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  state.renderingPreview ? t.export.renderingPreview : t.export.exporting,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: vm.cancel, child: Text(t.export.cancel)),
            ] else ...[
              FilledButton(
                onPressed: vm.exportVideo,
                child: Text(t.export.export),
              ),
            ],
            if (state.exportError != null) _error(state.exportError!),
            if (state.exportedPath != null) ...[
              const SizedBox(height: 16),
              Text(state.exportedPath!, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => _save(state.exportedPath!),
                icon: const Icon(Icons.save_alt),
                label: Text(t.export.save),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _preview(ExportUiState state) {
    if (state.previewUrl == null || state.previewUrl!.isEmpty) {
      return Center(
        child: Text(
          state.previewError ?? t.export.previewHint,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70),
        ),
      );
    }
    final textureId = _textureId;
    if (textureId == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Texture(textureId: textureId);
  }

  /// Play/pause and a scrub bar bound to the preview player.
  Widget _transport() {
    final vm = ref.read(exportViewModelProvider.notifier);
    return StreamBuilder<Duration>(
      stream: const Stream<Duration>.empty(),
      builder: (context, positionSnapshot) {
        final offset = Duration(
          milliseconds: ref.read(exportViewModelProvider).previewStartMs,
        );
        final position = offset + (positionSnapshot.data ?? Duration.zero);
        final duration = Duration(
          milliseconds: ref.read(exportViewModelProvider).durationMs,
        );
        final max = duration.inMilliseconds > 0
            ? duration.inMilliseconds.toDouble()
            : 1.0;
        final value = _dragValue ??
            position.inMilliseconds.clamp(0, max.toInt()).toDouble();
        final label = '${_mmss(position)} / ${_mmss(duration)}';
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                StreamBuilder<bool>(
                  stream: const Stream<bool>.empty(),
                  builder: (context, playing) => IconButton(
                    icon: Icon(
                      playing.data == true ? Icons.pause : Icons.play_arrow,
                    ),
                    onPressed: null,
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: value,
                    max: max,
                    onChanged: (v) => setState(() => _dragValue = v),
                    onChangeEnd: (v) {
                      setState(() => _dragValue = null);
                      vm.seekPreview(v.round());
                    },
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _mmss(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  String _sourceLabel(Source source) {
    final name = source.displayName;
    if (name != null && name.trim().isNotEmpty) return name;
    final origin = source.origin;
    if (origin is LocalFileOrigin) {
      final parts = origin.path.split(RegExp(r'[/\\]'));
      return parts.isEmpty ? origin.path : parts.last;
    }
    return source.id;
  }

  Widget _error(String message) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}
