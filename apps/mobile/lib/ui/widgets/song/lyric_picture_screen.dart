import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart' show DeviceGestureSettings;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api/api_client.dart';
import '../../../core/core.dart';
import '../../../state/app_store.dart';
import '../../theme.dart';
import '../common.dart';
import '../picture/filter_menu.dart';
import '../picture/font_sheet.dart';
import '../picture/picture_design.dart';
import '../picture/word_styler.dart';
import 'lyric_picture.dart';

/// "Dedicate": lyrics as a picture with a photo and a dedication, made on
/// the phone and shared (port of the picture half of the web `LyricPicture`).
///
/// The words can be dragged anywhere on the picture; Font changes their
/// style, size and colour; Filters blur or shade the photo or put a solid
/// panel behind the words; Style words colours single words or makes them
/// bold or slanted. "Save draft" keeps the design (never the photo) on the
/// song, and it comes back when the screen opens again.
class LyricPictureScreen extends StatefulWidget {
  const LyricPictureScreen({super.key, required this.song});

  final Song song;

  @override
  State<LyricPictureScreen> createState() => _LyricPictureScreenState();
}

/// One picture to make: its label ("Chorus"), its paragraphs and their line ids.
typedef _Page = ({String label, List<List<String>> sections, List<List<String>> ids});

/// What is open under the picture's toolbar.
enum _Tool { none, filter, words }

/// Where the painter last put the lyrics, in picture pixels.
class _LyricsBox {
  Rect? rect;
}

class _LyricPictureScreenState extends State<LyricPictureScreen> {
  late final List<LyricSection> _sections = lyricSections(widget.song);
  late Set<String> _chosen;
  final _to = TextEditingController();
  final _from = TextEditingController();
  final _message = TextEditingController();
  final _shareKey = GlobalKey();
  final _lyricsBox = _LyricsBox();

  ui.Image? _photo;
  double? _photoLum;
  int _lumRun = 0;

  /// The design, apart from the chosen lines and the dedication (kept above).
  PictureDesign _d = const PictureDesign();

  int _page = 0;
  bool _sharing = false;
  ({NoticeTone tone, String text})? _note;

  _Tool _tool = _Tool.none;
  PictureFilter _filter = PictureFilter.light;

  /// Dragging the words (not the photo), and where their middle is now.
  bool _draggingText = false;
  Offset _dragCentre = Offset.zero;

  /// The design as last saved (or loaded), to tell whether there is anything to save.
  String? _savedJson;
  bool _saving = false;
  bool _archiving = false;

  /// A draft is on the server (saved here, or found when the screen opened).
  bool _hasDraft = false;

  /// Whether the user changed anything before the saved draft arrived (then it isn't applied).
  bool _touched = false;

  /// Whether the lyrics fit, by the layout that decides it (not the photo).
  final Map<String, bool> _fitCache = {};

  ApiClient? get _api => context.getInheritedWidgetOfExactType<AppScope>()?.notifier?.api;

  PictureShape get _shape => PictureShape.values.asNameMap()[_d.shape] ?? PictureShape.portrait;

  @override
  void initState() {
    super.initState();
    final first = _sections.where((s) => s.chorus).firstOrNull ?? _sections.firstOrNull;
    _chosen = {...?first?.lines.map((l) => l.id)};
    for (final c in [_to, _from, _message]) {
      c.addListener(_changed);
    }
    _savedJson = jsonEncode(_design.toJson());
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDraft());
  }

  void _changed() => setState(() {
    _note = null;
    _touched = true;
  });

  @override
  void dispose() {
    _to.dispose();
    _from.dispose();
    _message.dispose();
    _photo?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- design

  /// Everything to save.
  PictureDesign get _design => _d.copyWith(
    lines: [
      for (final s in _sections)
        for (final l in s.lines)
          if (_chosen.contains(l.id)) l.id,
    ],
    to: _to.text,
    from: _from.text,
    message: _message.text,
    photo: _photo != null || _d.photo,
  );

  bool get _dirty => jsonEncode(_design.toJson()) != _savedJson;

  void _setDesign(PictureDesign d) => setState(() {
    _d = d;
    _note = null;
    _touched = true;
  });

  Future<void> _loadDraft() async {
    final api = _api;
    if (api == null || !mounted) return;
    Map<String, dynamic>? saved;
    try {
      saved = await api.songPicture(widget.song.id);
    } catch (e) {
      debugPrint('lyric picture draft: $e');
      return;
    }
    if (saved == null || !mounted || _touched) return;
    final d = PictureDesign.fromJson(saved);
    final known = {for (final s in _sections) ...s.lines.map((l) => l.id)};
    final lines = d.lines?.where(known.contains).toSet();
    setState(() {
      _d = d.copyWith(photo: false);
      if (lines != null && lines.isNotEmpty) _chosen = lines;
      _page = 0;
    });
    for (final (c, v) in [(_to, d.to), (_from, d.from), (_message, d.message)]) {
      c.removeListener(_changed);
      c.text = v;
      c.addListener(_changed);
    }
    _savedJson = jsonEncode(_design.toJson());
    _hasDraft = true;
    unawaited(_fontsReady());
    setState(
      () => _note = (
        tone: NoticeTone.info,
        text: d.photo && _photo == null
            ? 'Your saved draft is back. Choose your photo again: photos stay on your phone.'
            : 'Your saved draft is back.',
      ),
    );
  }

  Future<void> _save() async {
    final api = _api;
    if (api == null || _saving) return;
    final d = _design;
    if (d.jsonBytes > 16000) {
      setState(() => _note = (tone: NoticeTone.error, text: 'This design is too big to save. Remove some word styles.'));
      return;
    }
    setState(() {
      _saving = true;
      _note = null;
    });
    try {
      await api.saveSongPicture(widget.song.id, d.toJson());
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _savedJson = jsonEncode(d.toJson());
      _hasDraft = true;
      setState(() => _note = (tone: NoticeTone.info, text: 'Draft saved. It opens here again next time (without the photo).'));
    } catch (e) {
      if (!mounted) return;
      final older = e is ApiException && (e.status == 404 || e.status == 405);
      setState(
        () => _note = (tone: NoticeTone.error, text: older ? "This server can't keep picture drafts yet." : errorText(e)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _archive() async {
    final api = _api;
    if (api == null || _archiving) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Archive this song?'),
        content: const Text(
          'It leaves your songs but nothing is deleted. Find it in Create › Song history › Archived, where you can bring it back.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Archive')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _archiving = true);
    try {
      await api.archiveSong(widget.song.id);
      if (!mounted) return;
      final store = context.getInheritedWidgetOfExactType<AppScope>()?.notifier;
      if (store != null) unawaited(store.loadSongs(silent: true));
      HapticFeedback.mediumImpact();
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Archived “${widget.song.title}”. It\'s in Create › Song history › Archived.')),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _archiving = false;
        _note = (tone: NoticeTone.error, text: errorText(e));
      });
    }
  }

  /// Repaints once the chosen font's files have arrived.
  Future<void> _fontsReady() async {
    if (!useGoogleFonts) return;
    try {
      await GoogleFonts.pendingFonts();
    } catch (_) {}
    if (mounted) {
      setState(_fitCache.clear);
    }
  }

  /// The script of the song's words, which decides the fonts on offer.
  late final LyricScript _script = scriptOf(widget.song.lines.map((l) => l.text));

  void _openFont() => showFontSheet(
    context,
    fonts: fontsFor(_script),
    value: (family: pictureFont(_d.font, _script).id, size: _d.size, color: _d.color),
    onChanged: (v) {
      final newFont = v.family != pictureFont(_d.font, _script).id;
      _setDesign(_d.copyWith(font: v.family, size: v.size, color: v.color));
      if (newFont) unawaited(_fontsReady());
    },
  );

  // ---------------------------------------------------------------- pages and fit

  List<_Page> get _pages {
    final parts = [
      for (final s in _sections)
        (
          label: s.label,
          lines: [
            for (final l in s.lines)
              if (_chosen.contains(l.id)) l,
          ],
        ),
    ].where((s) => s.lines.isNotEmpty).toList();
    if (!_d.split || parts.length < 2) {
      return [
        (
          label: '',
          sections: [for (final p in parts) p.lines.map((l) => l.text).toList()],
          ids: [for (final p in parts) p.lines.map((l) => l.id).toList()],
        ),
      ];
    }
    // A chorus that comes back with the same words would be the same picture again.
    final seen = <String>{};
    return [
      for (final p in parts)
        if (seen.add(p.lines.map((l) => l.text).join('\n')))
          (label: p.label, sections: [p.lines.map((l) => l.text).toList()], ids: [p.lines.map((l) => l.id).toList()]),
    ];
  }

  LyricPictureSpec _spec(BuildContext context, _Page page) {
    final c = context.colors;
    return LyricPictureSpec(
      shape: _shape,
      title: widget.song.title,
      sections: page.sections,
      lineIds: page.ids,
      accent: c.accent,
      accent2: c.accent2,
      photo: _photo,
      photoLuminance: _photoLum,
      focus: _d.focus,
      blur: _d.blur,
      light: _d.light,
      to: _to.text,
      from: _from.text,
      message: _message.text,
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
      font: pictureFont(_d.font, _script),
      marks: _d.marks,
      position: _d.position,
      size: _d.size,
      fontColor: _d.color,
      backdrop: _d.backdrop,
      backdropColor: _d.backdropColor,
    );
  }

  bool _fits(LyricPictureSpec p) {
    final key = [
      p.shape.name,
      p.to.trim(),
      p.from.trim(),
      p.message.trim(),
      p.fontFamily,
      p.font?.id,
      p.size,
      p.backdrop.name,
      jsonEncode([for (final m in p.marks) m.toJson()]),
      ...p.sections.map((s) => s.join('\n')),
    ].join('\u0000');
    return _fitCache[key] ??= () {
      final recorder = ui.PictureRecorder();
      final fits = paintLyricPicture(Canvas(recorder), p);
      recorder.endRecording().dispose();
      return fits;
    }();
  }

  // ---------------------------------------------------------------- photo

  Future<void> _updateLuminance() async {
    final photo = _photo;
    final run = ++_lumRun;
    if (photo == null) return;
    final lum = await photoLuminance(photo, _shape, _d.focus);
    if (mounted && run == _lumRun) setState(() => _photoLum = lum);
  }

  Future<void> _pickPhoto() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.image);
      if (f == null || !mounted) return;
      final bytes = await f.readAsBytes();
      // Big enough for a 1080 × 1920 picture, small enough to keep memory in check.
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (w, h) {
          const max = 2160;
          final side = w > h ? w : h;
          if (side <= max) return ui.TargetImageSize(width: w, height: h);
          return ui.TargetImageSize(width: (w * max / side).round(), height: (h * max / side).round());
        },
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      final old = _photo;
      setState(() {
        _photo = frame.image;
        _photoLum = null;
        _d = _d.copyWith(focus: const Offset(0.5, 0.5), photo: true);
        _note = null;
        _touched = true;
      });
      old?.dispose();
      unawaited(_updateLuminance());
    } catch (e) {
      debugPrint('lyric picture photo: $e');
      if (mounted) {
        setState(() => _note = (tone: NoticeTone.error, text: 'This photo could not be opened. Try a JPG or PNG.'));
      }
    }
  }

  void _removePhoto() {
    final old = _photo;
    setState(() {
      _photo = null;
      _photoLum = null;
      _d = _d.copyWith(photo: false);
      _note = null;
      if (_tool == _Tool.filter && _filter == PictureFilter.blur) _tool = _Tool.none;
    });
    old?.dispose();
  }

  // ---------------------------------------------------------------- dragging

  void _panStart(Offset local, double previewWidth) {
    final scale = _shape.width / previewWidth;
    final rect = _lyricsBox.rect;
    _draggingText = rect != null && rect.inflate(24).contains(local * scale);
    if (_draggingText) _dragCentre = rect!.center;
  }

  void _panUpdate(Offset delta, double previewWidth) {
    if (_draggingText) {
      final rect = _lyricsBox.rect;
      if (rect == null) return;
      final w = _shape.width, h = _shape.height;
      _dragCentre += delta * (w / previewWidth);
      final at = clampLyricCentre(Offset(_dragCentre.dx / w, _dragCentre.dy / h), rect.size, w, h);
      _setDesign(_d.copyWith(position: at));
    } else {
      _dragPhoto(delta, previewWidth);
    }
  }

  /// Dragging the photo (not the words) moves the part of it that is in view.
  void _dragPhoto(Offset delta, double previewWidth) {
    final photo = _photo;
    if (photo == null) return;
    final iw = photo.width.toDouble(), ih = photo.height.toDouble();
    final crop = coverCrop(iw, ih, _shape.width, _shape.height, _d.focus);
    final perPx = crop.width / previewWidth;
    double shift(double at, double px, double spare) => spare < 1 ? at : (at - px * perPx / spare).clamp(0.0, 1.0);
    _setDesign(
      _d.copyWith(focus: Offset(shift(_d.focus.dx, delta.dx, iw - crop.width), shift(_d.focus.dy, delta.dy, ih - crop.height))),
    );
  }

  void _toggle(Iterable<String> ids, bool on) {
    HapticFeedback.selectionClick();
    setState(() {
      _note = null;
      _touched = true;
      for (final id in ids) {
        on ? _chosen.add(id) : _chosen.remove(id);
      }
    });
  }

  Future<void> _share(List<_Page> pages) async {
    if (_sharing) return;
    final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    setState(() {
      _sharing = true;
      _note = null;
    });
    try {
      if (useGoogleFonts) await GoogleFonts.pendingFonts().catchError((Object _) => const <void>[]);
      if (!mounted) return;
      final files = <XFile>[];
      final names = <String>[];
      for (var i = 0; i < pages.length; i++) {
        final made = await renderLyricPicture(_spec(context, pages[i]));
        final name = pictureFileName(widget.song.title, page: pages.length > 1 ? i + 1 : null);
        files.add(XFile.fromData(made.png, mimeType: 'image/png', name: name));
        names.add(name);
      }
      await SharePlus.instance.share(
        ShareParams(files: files, fileNameOverrides: names, title: widget.song.title, sharePositionOrigin: origin),
      );
    } catch (e) {
      debugPrint('lyric picture share: $e');
      if (mounted) {
        setState(() => _note = (tone: NoticeTone.error, text: "Sharing didn't work. Please try again."));
      }
    }
    if (mounted) setState(() => _sharing = false);
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pages = _pages;
    final current = _page.clamp(0, pages.length - 1);
    final page = pages[current];
    final spec = _spec(context, page);
    final empty = _chosen.isEmpty;
    final fits = pages.every((p) => _fits(spec.withSections(p.sections, p.ids)));
    final screen = MediaQuery.sizeOf(context);
    final maxH = screen.height * 0.55;
    final bottomPad = AppSpacing.xxl + MediaQuery.paddingOf(context).bottom;
    final allIds = [for (final s in _sections) ...s.lines.map((l) => l.id)];
    final allChosen = allIds.every(_chosen.contains);
    final chosenSections = _sections.where((s) => s.lines.any((l) => _chosen.contains(l.id))).length;
    final hasApi = _api != null;
    final dirty = _dirty;

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: const Text('Dedicate this song'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, bottomPad),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: AspectRatio(
                aspectRatio: _shape.width / _shape.height,
                child: LayoutBuilder(
                  // A small slop so dragging on the picture moves the words, not the page.
                  builder: (context, box) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 4)),
                    child: GestureDetector(
                      key: const ValueKey('picture-preview'),
                      onPanStart: (d) => _panStart(d.localPosition, box.maxWidth),
                      onPanUpdate: (d) => _panUpdate(d.delta, box.maxWidth),
                      onPanEnd: (_) {
                        if (!_draggingText && _photo != null) unawaited(_updateLuminance());
                        _draggingText = false;
                      },
                      child: Semantics(
                        image: true,
                        label: 'Preview of your lyric picture',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: CustomPaint(size: Size.infinite, painter: _PreviewPainter(spec, _lyricsBox)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _photo != null ? 'Drag the words to move them, or the photo around them.' : 'Drag the words to move them.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall?.copyWith(color: c.textMuted),
          ),
          if (pages.length > 1) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous picture',
                  onPressed: current == 0 ? null : () => setState(() => _page = current - 1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Text('${page.label} · ${current + 1} of ${pages.length}', style: context.text.bodyMedium),
                IconButton(
                  tooltip: 'Next picture',
                  onPressed: current == pages.length - 1 ? null : () => setState(() => _page = current + 1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              ToolChip(icon: Icons.text_fields_rounded, label: 'Font', onTap: _openFont),
              FilterMenuButton(
                hasPhoto: _photo != null,
                opaque: _d.backdrop == BackdropType.opaque,
                onSelected: (f) => setState(() {
                  _filter = f;
                  _tool = _Tool.filter;
                  if (f == PictureFilter.opaque && _d.backdrop != BackdropType.opaque) {
                    _d = _d.copyWith(backdrop: BackdropType.opaque);
                    _touched = true;
                  }
                }),
              ),
              ToolChip(
                icon: Icons.format_color_text_rounded,
                label: 'Style words',
                selected: _tool == _Tool.words,
                onTap: () => setState(() => _tool = _tool == _Tool.words ? _Tool.none : _Tool.words),
              ),
              if (_d.position != null)
                ToolChip(
                  icon: Icons.center_focus_strong_rounded,
                  label: 'Centre',
                  onTap: () => _setDesign(_d.copyWith(position: null)),
                ),
            ],
          ),
          if (_tool == _Tool.filter) ...[
            const SizedBox(height: AppSpacing.md),
            FilterPanel(
              filter: _filter,
              design: _d,
              onChanged: _setDesign,
              onClose: () => setState(() => _tool = _Tool.none),
            ),
          ],
          if (_tool == _Tool.words && !empty) ...[
            const SizedBox(height: AppSpacing.md),
            WordStyler(
              lines: [
                for (var i = 0; i < page.sections.length; i++)
                  for (var j = 0; j < page.sections[i].length; j++) (id: page.ids[i][j], text: page.sections[i][j]),
              ],
              marks: _d.marks,
              onChanged: (m) => _setDesign(_d.copyWith(marks: m)),
              onClose: () => setState(() => _tool = _Tool.none),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          PrimaryButton(
            key: _shareKey,
            label: pages.length > 1 ? 'Share ${pages.length} pictures' : 'Share picture',
            icon: Icons.ios_share_rounded,
            busy: _sharing,
            onPressed: empty || !fits || _sharing ? null : () => _share(pages),
          ),
          if (hasApi) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: GhostButton(
                    label: dirty || !_hasDraft ? 'Save draft' : 'Draft saved',
                    icon: dirty || !_hasDraft ? Icons.save_outlined : Icons.check_rounded,
                    height: 44,
                    onPressed: _saving || !dirty ? null : _save,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                TextButton.icon(
                  onPressed: _archiving ? null : _archive,
                  icon: const Icon(Icons.archive_outlined, size: 20),
                  label: const Text('Archive song'),
                  style: TextButton.styleFrom(foregroundColor: c.textMuted),
                ),
              ],
            ),
          ],
          if (empty || !fits) ...[
            const SizedBox(height: AppSpacing.md),
            Notice(
              tone: NoticeTone.warn,
              child: Text(
                empty
                    ? 'Choose at least one line.'
                    : "That's too much for this picture. Choose fewer lines, a taller shape or one picture per paragraph.",
              ),
            ),
          ],
          if (_note case final note?) ...[
            const SizedBox(height: AppSpacing.md),
            Notice(tone: note.tone, child: Text(note.text)),
          ],
          const SizedBox(height: AppSpacing.xxl),
          const _Label('Dedicate it'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _to,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(hintText: 'For (name)', counterText: ''),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: TextField(
                  controller: _from,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(hintText: 'From (name)', counterText: ''),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _message,
            maxLength: 120,
            minLines: 2,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Short message (optional)', counterText: ''),
          ),
          const SizedBox(height: AppSpacing.xl),
          const _Label('Photo', hint: 'Your photo stays on this phone'),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: _photo == null ? 'Choose photo' : 'Change photo',
                  icon: Icons.add_photo_alternate_outlined,
                  height: 46,
                  onPressed: _pickPhoto,
                ),
              ),
              if (_photo != null) ...[
                const SizedBox(width: AppSpacing.sm),
                TextButton(onPressed: _removePhoto, child: const Text('Remove')),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          const _Label('Shape'),
          SegmentedControl<PictureShape>(
            segments: [for (final s in PictureShape.values) Segment(s, s.label)],
            selected: _shape,
            onChanged: (s) {
              _setDesign(_d.copyWith(shape: s.name));
              unawaited(_updateLuminance());
            },
          ),
          const SizedBox(height: AppSpacing.xl),
          _Label('Lyrics', hint: '${_chosen.length} ${_chosen.length == 1 ? 'line' : 'lines'}'),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              ChoicePill(label: 'All', selected: allChosen, onTap: () => _toggle(allIds, !allChosen)),
              for (final s in _sections)
                Builder(
                  builder: (_) {
                    final ids = s.lines.map((l) => l.id);
                    final all = ids.every(_chosen.contains);
                    return ChoicePill(label: s.label, selected: all, onTap: () => _toggle(ids, !all));
                  },
                ),
            ],
          ),
          if (chosenSections > 1) ...[
            const SizedBox(height: AppSpacing.md),
            SegmentedControl<bool>(
              segments: const [Segment(false, 'All in one picture'), Segment(true, 'One per paragraph')],
              selected: _d.split,
              onChanged: (v) {
                _setDesign(_d.copyWith(split: v));
                _page = 0;
              },
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Material(
            color: c.fill,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final s in _sections) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
                      child: Text(
                        s.label,
                        style: context.text.labelMedium?.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                      ),
                    ),
                    for (final l in s.lines)
                      CheckboxListTile(
                        value: _chosen.contains(l.id),
                        onChanged: (v) => _toggle([l.id], v ?? false),
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                        activeColor: c.accent,
                        title: Text(l.text, style: context.text.bodyMedium),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.spec, this.box);

  final LyricPictureSpec spec;
  final _LyricsBox box;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / spec.shape.width);
    box.rect = null;
    paintLyricPicture(canvas, spec, onLyrics: (r) => box.rect = r);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PreviewPainter old) => true;
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(text, style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        if (hint != null) ...[
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(hint!, style: context.text.bodySmall?.copyWith(color: context.colors.textMuted)),
          ),
        ],
      ],
    ),
  );
}
