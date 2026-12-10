import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'translations.dart';

abstract class LanguageStore {
  Future<String?> read();
  Future<void> write(String code);
}

class PreferenceLanguageStore implements LanguageStore {
  final _preferences = SharedPreferencesAsync();
  @override
  Future<String?> read() => _preferences.getString('safespot.language');
  @override
  Future<void> write(String code) =>
      _preferences.setString('safespot.language', code);
}

class AppLanguage extends ChangeNotifier {
  AppLanguage({this.store, String initialCode = 'en'})
    : _code = supported.contains(initialCode) ? initialCode : 'en';
  static const supported = ['en', 'zh', 'es'];
  final LanguageStore? store;
  String _code;
  bool _disposed = false;
  Future<void> _saving = Future.value();
  String get code => _code;
  Locale get locale => Locale(_code);

  Future<void> load() async {
    try {
      final saved = await store?.read();
      if (!_disposed && supported.contains(saved)) {
        _code = saved!;
        notifyListeners();
      }
    } catch (_) {
      /* Language switching still works if local storage is unavailable. */
    }
  }

  void choose(String code) {
    if (!supported.contains(code) || code == _code) return;
    _code = code;
    notifyListeners();
    _saving = _saving.then((_) async {
      try {
        await store?.write(code);
      } catch (_) {
        /* Keep the in-memory choice. */
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class LanguageScope extends InheritedNotifier<AppLanguage> {
  const LanguageScope({
    super.key,
    required AppLanguage language,
    required super.child,
  }) : super(notifier: language);
  static AppLanguage? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LanguageScope>()?.notifier;
}

extension LocalizedContext on BuildContext {
  String tr(String source) => translate(
    source,
    Localizations.maybeLocaleOf(this)?.languageCode ?? 'en',
  );
}

String translate(String source, String code) {
  if (code == 'en') return source;
  final pair = translations[source];
  if (pair != null) return code == 'zh' ? pair.$1 : pair.$2;
  for (final entry in _templates) {
    final match = entry.pattern.firstMatch(source);
    if (match == null) continue;
    var result = code == 'zh' ? entry.values.$1 : entry.values.$2;
    for (var index = 0; index < entry.names.length; index++) {
      result = result.replaceAll(
        '{${entry.names[index]}}',
        translate(match.group(index + 1)!, code),
      );
    }
    return result;
  }
  return source;
}

final _templates = [
  for (final entry in translations.entries)
    if (entry.key.contains(RegExp(r'\{\w+\}')))
      _TranslationTemplate(entry.key, entry.value),
]..sort((a, b) => b.literalLength.compareTo(a.literalLength));

class _TranslationTemplate {
  _TranslationTemplate(String key, this.values) {
    literalLength = key.replaceAll(RegExp(r'\{\w+\}'), '').length;
    final matches = RegExp(r'\{(\w+)\}').allMatches(key).toList();
    names = matches.map((m) => m.group(1)!).toList();
    var expression = '^';
    var end = 0;
    for (final match in matches) {
      expression +=
          '${RegExp.escape(key.substring(end, match.start))}([\\s\\S]+?)';
      end = match.end;
    }
    pattern = RegExp('$expression${RegExp.escape(key.substring(end))}\$');
  }
  final (String, String) values;
  late final int literalLength;
  late final List<String> names;
  late final RegExp pattern;
}

/// Only wrap application UI copy. User-written report/message contents use Text.
class AppText extends StatelessWidget {
  const AppText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.semanticsLabel,
  });
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final String? semanticsLabel;
  @override
  Widget build(BuildContext context) => Text(
    context.tr(data),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
    softWrap: softWrap,
    semanticsLabel: semanticsLabel == null ? null : context.tr(semanticsLabel!),
  );
}

class LanguagePicker extends StatelessWidget {
  const LanguagePicker({super.key});
  @override
  Widget build(BuildContext context) {
    final language = LanguageScope.maybeOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.language, size: 20),
        const SizedBox(width: 8),
        DropdownButton<String>(
          key: const Key('language-picker'),
          value: language?.code ?? 'en',
          underline: const SizedBox.shrink(),
          items: const [
            DropdownMenuItem(value: 'en', child: Text('English')),
            DropdownMenuItem(value: 'zh', child: Text('中文')),
            DropdownMenuItem(value: 'es', child: Text('Español')),
          ],
          onChanged: language == null
              ? null
              : (value) {
                  if (value != null) language.choose(value);
                },
        ),
      ],
    );
  }
}
