import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';

import '../src/rust/api/lyrics_api.dart';

/// BLRC editor with real-time validation and channel-aware syntax highlighting.
class BlrcEditor extends StatefulWidget {
  const BlrcEditor({super.key, required this.filePath});

  final String filePath;

  @override
  State<BlrcEditor> createState() => _BlrcEditorState();
}

class _BlrcSyntaxController extends TextEditingController {
  _BlrcSyntaxController() : super();

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final children = <TextSpan>[];
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) children.add(const TextSpan(text: '\n'));
      children.add(_highlightLine(lines[i], style));
    }
    return TextSpan(style: style, children: children);
  }

  static TextSpan _highlightLine(String line, TextStyle? baseStyle) {
    TextStyle s(Color c) => (baseStyle ?? const TextStyle()).copyWith(color: c);
    if (line.startsWith('###'))
      return TextSpan(text: line, style: s(const Color(0xFF569CD6)));
    if (line.startsWith('!['))
      return TextSpan(text: line, style: s(const Color(0xFFD16969)));
    if (line.startsWith('[') && line.contains(']')) {
      final b = line.indexOf(']');
      return TextSpan(
        children: [
          TextSpan(
            text: line.substring(0, b + 1),
            style: s(const Color(0xFF6A9955)),
          ),
          TextSpan(text: line.substring(b + 1)),
        ],
      );
    }
    return TextSpan(text: line);
  }
}

class _BlrcEditorState extends State<BlrcEditor> {
  late final _BlrcSyntaxController _controller;
  final _focusNode = FocusNode();
  bool _isLoading = true;
  bool _hasChanges = false;
  String? _fileError;
  String? _parseError;
  int? _parseErrorLine;
  Timer? _validateTimer;

  @override
  void initState() {
    super.initState();
    _controller = _BlrcSyntaxController();
    _loadFile();
    _controller.addListener(_onChanged);
  }

  Future<void> _loadFile() async {
    try {
      final file = File(widget.filePath);
      if (!await file.exists()) {
        setState(() {
          _fileError = 'File not found';
          _isLoading = false;
        });
        return;
      }
      _controller.text = await file.readAsString();
      _runValidation();
      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _fileError = 'Failed to load: $e';
        _isLoading = false;
      });
    }
  }

  void _onChanged() {
    if (!_hasChanges) setState(() => _hasChanges = true);
    _validateTimer?.cancel();
    _validateTimer = Timer(const Duration(milliseconds: 600), _runValidation);
  }

  Future<void> _runValidation() async {
    try {
      await parseLyrics(content: _controller.text, formatHint: 'blrc');
      if (mounted)
        setState(() {
          _parseError = null;
          _parseErrorLine = null;
        });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      final m = RegExp(r'line (\d+)').firstMatch(msg);
      setState(() {
        _parseError = msg;
        _parseErrorLine = m != null ? int.tryParse(m.group(1)!) : null;
      });
    }
  }

  void _goToErrorLine() {
    if (_parseErrorLine == null) return;
    final text = _controller.text;
    var start = 0;
    for (var i = 1; i < _parseErrorLine!; i++) {
      final nl = text.indexOf('\n', start);
      if (nl < 0) break;
      start = nl + 1;
    }
    var end = text.indexOf('\n', start);
    if (end < 0) end = text.length;
    _controller.selection = TextSelection(baseOffset: start, extentOffset: end);
    _focusNode.requestFocus();
  }

  Future<void> _save() async {
    _validateTimer?.cancel();
    await _runValidation();
    if (_parseError != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Parse Errors'),
          content: Text('The BLRC has errors:\n\n$_parseError\n\nSave anyway?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await File(widget.filePath).writeAsString(_controller.text);
      setState(() => _hasChanges = false);
      if (mounted)
        safeSnackBar(context, const SnackBar(content: Text('Saved.')));
    } catch (e) {
      if (mounted)
        safeSnackBar(context, SnackBar(content: Text('Save failed: $e')));
    }
  }

  Future<bool> _onWillPop() async {
    if (!_hasChanges) return true;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: const Text('Discard changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return r ?? false;
  }

  @override
  void dispose() {
    _validateTimer?.cancel();
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _onWillPop() && mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: isDark ? const Color(0xFF1E1E1E) : null,
        appBar: AppBar(
          title: Text(widget.filePath.split(Platform.pathSeparator).last),
          actions: [
            if (_parseError == null && !_isLoading)
              Icon(Icons.check_circle, color: Colors.green.shade400, size: 20)
            else if (!_isLoading)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.error_outline,
                  color: Colors.orange.shade300,
                  size: 20,
                ),
              ),
            const SizedBox(width: 8),
            if (_hasChanges)
              IconButton(
                icon: const Icon(Icons.save),
                tooltip: 'Save',
                onPressed: _save,
              ),
          ],
        ),
        body: Column(
          children: [
            if (_parseError != null)
              GestureDetector(
                onTap: _goToErrorLine,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  color: Colors.red.shade800,
                  child: Text(
                    _parseErrorLine != null
                        ? 'L$_parseErrorLine: $_parseError \u25B6'
                        : _parseError!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _fileError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _fileError!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    )
                  : TextField(
                      key: const ValueKey('blrc_editor'),
                      controller: _controller,
                      focusNode: _focusNode,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 14,
                        color: isDark
                            ? const Color(0xFFD4D4D4)
                            : const Color(0xFF333333),
                        height: 1.5,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.all(12),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
