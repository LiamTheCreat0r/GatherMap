import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/error/describe_error.dart';
import '../../../../core/theme/app_themes.dart';
import '../../../../core/widgets/loading_dots.dart';
import '../../domain/gif.dart';

/// Opens the GIF picker; resolves to the GIF tapped, or `null`.
Future<Gif?> showGifPicker(
  BuildContext context, {
  required GifSearch search,
  Duration debounce = const Duration(milliseconds: 350),
}) {
  return showModalBottomSheet<Gif>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.75,
      child: GifPickerSheet(search: search, debounce: debounce),
    ),
  );
}

/// A search field over a grid of GIFs: trending ones until something is
/// typed. Tapping one pops it.
class GifPickerSheet extends StatefulWidget {
  const GifPickerSheet({
    super.key,
    required this.search,
    this.debounce = const Duration(milliseconds: 350),
  });

  final GifSearch search;

  /// How long typing must pause before a search is sent.
  final Duration debounce;

  @override
  State<GifPickerSheet> createState() => _GifPickerSheetState();
}

class _GifPickerSheetState extends State<GifPickerSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  int _token = 0;
  List<Gif> _gifs = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(''));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(widget.debounce, () => unawaited(_load(text)));
  }

  Future<void> _load(String query) async {
    final token = ++_token;
    // The first load starts from initState, already marked as loading.
    if (!_loading || _error != null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final gifs = query.trim().isEmpty
          ? await widget.search.trending()
          : await widget.search.search(query);
      if (!mounted || token != _token) return;
      setState(() {
        _gifs = gifs;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _error = describeError(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textStyles = context.textStyles;

    Widget body;
    if (_loading && _gifs.isEmpty) {
      body = Center(child: LoadingDots(color: colors.accentColor));
    } else if (_error != null) {
      body = _Message(_error!);
    } else if (_gifs.isEmpty) {
      body = const _Message('Aucun GIF trouvé.');
    } else {
      body = GridView.builder(
        key: const ValueKey('gif-grid'),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 1.3,
        ),
        itemCount: _gifs.length,
        itemBuilder: (context, index) {
          final gif = _gifs[index];
          return Semantics(
            button: true,
            label: gif.title.isEmpty ? 'GIF' : gif.title,
            child: InkWell(
              key: ValueKey('gif-${gif.id}'),
              onTap: () => Navigator.of(context).pop(gif),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  color: colors.discreetBackgroundColor,
                  child: Image.network(
                    gif.previewUrl,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.broken_image_outlined,
                      color: colors.secondaryTextColor,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          child: TextField(
            key: const ValueKey('gif-search-field'),
            controller: _query,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            onSubmitted: (text) {
              _debounce?.cancel();
              unawaited(_load(text));
            },
            style: textStyles.bodyTextStyle.copyWith(
              color: colors.primaryTextColor,
            ),
            decoration: InputDecoration(
              // KLIPY's terms require this placeholder ("Search KLIPY").
              hintText: 'Rechercher sur KLIPY',
              prefixIcon: Icon(Icons.search, color: colors.secondaryTextColor),
              isDense: true,
              filled: true,
              fillColor: colors.mainBackgroundColor,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide(color: colors.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide(color: colors.borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide(color: colors.accentColor),
              ),
            ),
          ),
        ),
        Expanded(child: body),
        // KLIPY's guidelines suggest this mark wherever its results show.
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Powered by KLIPY',
            textAlign: TextAlign.center,
            style: textStyles.labelStyle.copyWith(
              color: colors.secondaryTextColor,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: context.textStyles.bodyTextStyle.copyWith(
            color: colors.secondaryTextColor,
          ),
        ),
      ),
    );
  }
}
