import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../api/api_client.dart';
import '../../../core/core.dart';
import '../../../state/app_store.dart';
import '../../../state/tools_controller.dart';
import '../../screens/auth_screen.dart';
import '../../screens/tools/tool_info.dart';
import '../../theme.dart';
import '../common.dart';
import '../create_flow_widgets.dart';
import '../song_rows.dart';
import 'tool_sound.dart';

/// One of a few choices, as a row with a tick (web `ChoiceRow`).
class ToolChoiceRow extends StatelessWidget {
  const ToolChoiceRow({
    super.key,
    required this.on,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.enabled = true,
  });

  final bool on;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Material(
          color: on ? c.tint(c.accent, 14) : c.fill,
          borderRadius: BorderRadius.circular(UiRadius.control),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  selected: on,
                  enabled: enabled,
                  child: InkWell(
                    onTap: enabled ? onTap : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
                        child: Row(
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: on ? c.accent : Colors.transparent,
                                shape: BoxShape.circle,
                                border: on ? null : Border.all(color: c.borderStrong, width: 1.5),
                              ),
                              child: on ? Icon(Icons.check_rounded, size: 14, color: c.accentInk) : null,
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: TextStyle(
                                      color: on ? c.accent : c.text,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (subtitle != null) ...[
                                    const SizedBox(height: 2),
                                    Text(subtitle!, style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// A square stand-in cover for a recording or result without a song.
class FileTile extends StatelessWidget {
  const FileTile({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.tint(c.text, 6),
        borderRadius: BorderRadius.circular(size >= 56 ? UiRadius.control : 10),
      ),
      child: Icon(Icons.audio_file_outlined, color: c.textMuted, size: size * 0.45),
    );
  }
}

/// A row of "Your results": the tool's icon (a spinner while it works), what
/// it worked on, the tool and how it went.
class ToolRunRow extends StatelessWidget {
  const ToolRunRow({super.key, required this.run, required this.onTap});

  final ToolRun run;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final active = run.status.active;
    final failed = run.status == ToolRunStatus.failed;
    final state = active
        ? '${run.step.isEmpty ? 'Waiting' : run.step} · ${run.progress}%'
        : failed
        ? "Didn't work"
        : relativeDate(run.createdAt.toIso8601String());
    final muted = context.text.bodySmall?.copyWith(color: c.textMuted);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.tint(c.text, 6), shape: BoxShape.circle),
                child: active
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent))
                    : Icon(toolText(run.tool).icon, size: 20, color: c.textMuted),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      run.source.name ?? 'My recording',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: toolName(run.tool)),
                          if (state.isNotEmpty)
                            TextSpan(
                              text: ' · $state',
                              style: failed ? TextStyle(color: c.danger) : null,
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- source picker

enum _SourceTab { songs, results, upload }

/// A file picked from the phone.
typedef PickedAudioFile = ({String name, Uint8List bytes});

/// Choose what to work on: a finished song, an earlier result, or a recording
/// from the phone (web `SourcePicker`).
class ToolSourcePicker extends StatefulWidget {
  const ToolSourcePicker({
    super.key,
    required this.choices,
    required this.value,
    required this.onChanged,
    this.loading = false,
    this.error,
    this.onRetry,
  });

  final SourceChoices choices;
  final PickedSource? value;
  final ValueChanged<PickedSource?> onChanged;

  /// The songs or results are still loading.
  final bool loading;
  final ApiException? error;
  final VoidCallback? onRetry;

  /// Opens the phone's file picker for a sound file. Replaced in tests.
  @visibleForTesting
  static Future<PickedAudioFile?> Function() pickAudio = _pickAudio;

  static Future<PickedAudioFile?> _pickAudio() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: audioTypeByEnding.keys.toList());
    if (files.isEmpty) return null;
    final f = files.first;
    return (name: f.name, bytes: await f.readAsBytes());
  }

  @override
  State<ToolSourcePicker> createState() => _ToolSourcePickerState();
}

class _ToolSourcePickerState extends State<ToolSourcePicker> {
  _SourceTab _tab = _SourceTab.songs;

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    if (value != null) return _Chosen(value: value, onChange: () => widget.onChanged(null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedControl<_SourceTab>(
          segments: const [
            Segment(_SourceTab.songs, 'Songs'),
            Segment(_SourceTab.results, 'Earlier results'),
            Segment(_SourceTab.upload, 'My recording'),
          ],
          selected: _tab,
          onChanged: (t) => setState(() => _tab = t),
        ),
        const SizedBox(height: AppSpacing.md),
        if (_tab == _SourceTab.upload)
          _UploadBox(onDone: widget.onChanged)
        else if (widget.error != null)
          ErrorView(error: widget.error!, compact: true, title: "Couldn't load these", onRetry: widget.onRetry)
        else if (widget.loading)
          const LoadingView(compact: true)
        else
          _Options(
            items: _tab == _SourceTab.songs ? widget.choices.songs : widget.choices.results,
            empty: _tab == _SourceTab.songs
                ? 'No finished songs yet. Create one, or use a recording.'
                : 'Nothing yet. What the tools make shows up here.',
            onPick: widget.onChanged,
          ),
      ],
    );
  }
}

String _sourceSubtitle(PickedSource s) => [
  if (s.source is ToolSongSource && s.song != null) songSubtitle(s.song!),
  if (s.durationMs > 0) formatMs(s.durationMs),
].join(' · ');

class _Chosen extends StatelessWidget {
  const _Chosen({required this.value, required this.onChange});

  final PickedSource value;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sub = _sourceSubtitle(value);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (value.song != null) SongCover(song: value.song!, size: 56) else const FileTile(size: 56),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(value.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(fontSize: 12.5, color: c.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              GhostButton(label: 'Change', height: 36, expand: false, onPressed: onChange),
            ],
          ),
          if (value.url != null) ...[
            const SizedBox(height: AppSpacing.md),
            ToolAudioPlayer(url: value.url!, label: value.name, durationMs: value.durationMs),
          ],
        ],
      ),
    );
  }
}

class _Options extends StatelessWidget {
  const _Options({required this.items, required this.empty, required this.onPick});

  final List<PickedSource> items;
  final String empty;
  final ValueChanged<PickedSource> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (items.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xl),
        child: Text(empty, style: context.text.bodyMedium?.copyWith(color: c.textMuted)),
      );
    }
    return ListGroup(
      dividerIndent: AppSpacing.lg + 48 + AppSpacing.md,
      children: [
        for (final s in items)
          Semantics(
            button: true,
            child: InkWell(
              key: ValueKey(s.source.key),
              onTap: () => onPick(s),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
                child: Row(
                  children: [
                    if (s.song != null) SongCover(song: s.song!, size: 48) else const FileTile(),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                          if (_sourceSubtitle(s).isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              _sourceSubtitle(s),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.bodySmall?.copyWith(color: c.textMuted),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _UploadBox extends StatefulWidget {
  const _UploadBox({required this.onDone});

  final ValueChanged<PickedSource> onDone;

  @override
  State<_UploadBox> createState() => _UploadBoxState();
}

class _UploadBoxState extends State<_UploadBox> {
  bool _busy = false;
  String? _error;

  /// The server said this needs an account.
  bool _signIn = false;

  Future<void> _take() async {
    if (_busy) return;
    setState(() {
      _error = null;
      _signIn = false;
    });
    final PickedAudioFile? file;
    try {
      file = await ToolSourcePicker.pickAudio();
    } catch (e) {
      debugPrint('file pick failed: $e');
      if (mounted) setState(() => _error = "Couldn't open that file. Try another one.");
      return;
    }
    if (file == null || !mounted) return;
    final type = audioTypeFor(file.name);
    if (type == null) {
      setState(() => _error = 'Choose a sound file: MP3, WAV, FLAC, M4A, AAC, OGG or WebM.');
      return;
    }
    setState(() => _busy = true);
    final api = AppScope.read(context).api;
    try {
      final upload = await api.uploadToolAudio(file.bytes, name: baseName(file.name), contentType: type);
      if (!mounted) return;
      widget.onDone(pickedFromUpload(upload, resolve: api.resolveMediaUrl));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (e.code == 'sign_in_required') {
          _signIn = true;
        } else {
          _error = e.userMessage;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = context.colors;
    final muted = context.text.bodyMedium?.copyWith(color: c.textMuted);
    // All guests share one account, so the server keeps recordings for signed-in users only.
    final guest = store.user?.isGuest ?? !store.api.hasToken;
    if (guest || _signIn) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sign in to use your own recordings.', style: context.text.titleMedium),
            const SizedBox(height: 4),
            Text('Your recordings are kept with your account.', style: muted),
            const SizedBox(height: AppSpacing.lg),
            GhostButton(
              label: 'Sign in',
              icon: Icons.login_rounded,
              expand: false,
              height: 44,
              onPressed: () async {
                await pushPage<void>(context, const AuthScreen());
                if (mounted) setState(() => _signIn = false);
              },
            ),
          ],
        ),
      );
    }
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'MP3, WAV, FLAC, M4A, AAC, OGG or WebM, up to 10 minutes. Use only recordings you have the right to use.',
            style: muted,
          ),
          const SizedBox(height: AppSpacing.lg),
          GhostButton(
            label: _busy ? 'Uploading' : 'Choose a file',
            icon: Icons.upload_rounded,
            expand: false,
            height: 44,
            onPressed: _busy ? null : _take,
          ),
          if (_busy) ...[
            const SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(minHeight: 3, color: c.accent, backgroundColor: c.border),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Notice(tone: NoticeTone.error, child: Text(_error!)),
          ],
        ],
      ),
    );
  }
}

/// A labelled slider with its value on the right (web `Slider` field).
class ToolSlider extends StatelessWidget {
  const ToolSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.text,
    required this.onChanged,
    this.step = 1,
    this.low,
    this.high,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final String text;
  final ValueChanged<int> onChanged;
  final String? low;
  final String? high;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final usable = max > min;
    final v = value.clamp(min, usable ? max : min).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label, hint: text),
        Semantics(
          label: label,
          value: text,
          child: Slider(
            value: v,
            min: min.toDouble(),
            max: usable ? max.toDouble() : min + 1,
            divisions: usable ? ((max - min) / step).round().clamp(1, 1000) : null,
            onChanged: usable ? (x) => onChanged(x.round()) : null,
          ),
        ),
        if (low != null || high != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Row(
              children: [
                Text(low ?? '', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
                const Spacer(),
                Text(high ?? '', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
              ],
            ),
          ),
      ],
    );
  }
}
