import 'dart:convert';

String _safeString(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  return value.toString();
}

int _safeInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

/// Parsed morphological inflection item from `words.exchange`
/// (e.g. `d:abandoned/p:abandoned/i:abandoning/3:abandons`).
class WordExchangeItem {
  const WordExchangeItem({
    required this.code,
    required this.label,
    required this.word,
  });

  final String code;
  final String label;
  final String word;
}

/// Example sentence item stored in `words.sentences_json`.
class WordSentence {
  const WordSentence({
    required this.en,
    required this.cn,
    this.source = '',
  });

  final String en;
  final String cn;
  final String source;

  factory WordSentence.fromJson(Map<String, dynamic> json) {
    return WordSentence(
      en: _safeString(json['en']).trim(),
      cn: _safeString(json['cn']).trim(),
      source: _safeString(json['source']).trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'en': en,
        'cn': cn,
        if (source.isNotEmpty) 'source': source,
      };
}

/// Phrase item stored in `words.phrases_json`.
class WordPhrase {
  const WordPhrase({
    required this.en,
    required this.cn,
  });

  final String en;
  final String cn;

  factory WordPhrase.fromJson(Map<String, dynamic> json) {
    return WordPhrase(
      en: _safeString(json['en']).trim(),
      cn: _safeString(json['cn']).trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'en': en,
        'cn': cn,
      };
}

/// Synonym group stored in `words.synonyms_json`.
class WordSynonymGroup {
  const WordSynonymGroup({
    required this.pos,
    required this.tran,
    required this.words,
  });

  final String pos;
  final String tran;
  final List<String> words;

  factory WordSynonymGroup.fromJson(Map<String, dynamic> json) {
    final rawWords = json['words'];
    final wordList = rawWords is List
        ? rawWords
            .map(
              (e) => e is Map
                  ? _safeString(e['word'] ?? e['w']).trim()
                  : _safeString(e).trim(),
            )
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    return WordSynonymGroup(
      pos: _safeString(json['pos']).trim(),
      tran: _safeString(json['tran']).trim(),
      words: wordList,
    );
  }

  Map<String, dynamic> toJson() => {
        'pos': pos,
        'tran': tran,
        'words': words,
      };
}

/// Related word item inside a [WordRelGroup].
class WordRelItem {
  const WordRelItem({
    required this.word,
    required this.tran,
  });

  final String word;
  final String tran;

  factory WordRelItem.fromJson(Map<String, dynamic> json) {
    return WordRelItem(
      word: _safeString(json['word']).trim(),
      tran: _safeString(json['tran']).trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'word': word,
        'tran': tran,
      };
}

/// Related word group stored in `words.rel_words_json`.
class WordRelGroup {
  const WordRelGroup({
    required this.pos,
    required this.words,
  });

  final String pos;
  final List<WordRelItem> words;

  factory WordRelGroup.fromJson(Map<String, dynamic> json) {
    final rawWords = json['words'];
    final items = <WordRelItem>[];
    if (rawWords is List) {
      for (final element in rawWords) {
        if (element is Map) {
          final item = WordRelItem.fromJson(Map<String, dynamic>.from(element));
          if (item.word.isNotEmpty) {
            items.add(item);
          }
        }
      }
    }
    return WordRelGroup(
      pos: _safeString(json['pos']).trim(),
      words: List<WordRelItem>.unmodifiable(items),
    );
  }

  Map<String, dynamic> toJson() => {
        'pos': pos,
        'words': words.map((e) => e.toJson()).toList(),
      };
}

/// Orthographically similar distractor stored in `words.distractors_json`.
class WordDistractor {
  const WordDistractor({
    required this.word,
    required this.translation,
  });

  final String word;
  final String translation;

  factory WordDistractor.fromJson(Map<String, dynamic> json) {
    return WordDistractor(
      word: _safeString(json['word']).trim(),
      translation: _safeString(json['translation']).trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'word': word,
        'translation': translation,
      };
}

/// Read-only dictionary word entry mapped strictly to `vocab.db` -> `words`.
class WordEntry {
  const WordEntry({
    required this.id,
    required this.word,
    required this.wordLower,
    required this.phoneticUk,
    required this.phoneticUs,
    required this.translation,
    required this.definition,
    required this.pos,
    required this.collins,
    required this.oxford,
    required this.tags,
    required this.bnc,
    required this.frq,
    required this.exchange,
    required this.sentences,
    required this.phrases,
    required this.synonyms,
    required this.relWords,
    required this.remMethod,
    required this.syllableWord,
    required this.distractors,
    this.wordRank,
  });

  final int id;
  final String word;
  final String wordLower;
  final String phoneticUk;
  final String phoneticUs;
  final String translation;
  final String definition;
  final String pos;
  final int collins;
  final int oxford;
  final String tags;
  final int bnc;
  final int frq;
  final String exchange;
  final List<WordSentence> sentences;
  final List<WordPhrase> phrases;
  final List<WordSynonymGroup> synonyms;
  final List<WordRelGroup> relWords;
  final String remMethod;
  final String syllableWord;
  final List<WordDistractor> distractors;

  /// Optional rank populated when queried via `book_words` join.
  final int? wordRank;

  /// Maps standard exam tag codes (`cet4`/`cet6`/`ky`/`gk`/`zk`/`ielts`/`toefl`/`gre`)
  /// into concise Chinese/standard display badges.
  static const Map<String, String> _examTagLabels = {
    'zk': '中考',
    'gk': '高考',
    'cet4': '四级',
    'cet6': '六级',
    'ky': '考研',
    'ielts': '雅思',
    'toefl': '托福',
    'gre': 'GRE',
  };

  /// Maps ECDICT `exchange` inflection codes to readable Chinese labels.
  static const Map<String, String> _exchangeLabels = {
    '0': '原形',
    'p': '过去式',
    'd': '过去分词',
    'i': '现在分词',
    '3': '第三人称单数',
    's': '复数',
    'r': '比较级',
    't': '最高级',
  };

  /// Formats a single raw exam tag token into a concise display label.
  static String formatExamTag(String rawTag) {
    final normalized = rawTag.trim().toLowerCase();
    if (normalized.isEmpty) return '';
    return _examTagLabels[normalized] ?? rawTag.trim().toUpperCase();
  }

  /// Exam tags split into raw tokens (e.g. `['cet4', 'cet6', 'ky']`).
  List<String> get tagList => tags.trim().isEmpty
      ? const []
      : tags
          .trim()
          .split(RegExp(r'[\s,/]+'))
          .where((t) => t.isNotEmpty)
          .toList(growable: false);

  /// Deduplicated human-readable exam tag badges (e.g. `['四级', '六级', '考研']`).
  List<String> get displayTagLabels {
    if (tagList.isEmpty) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final raw in tagList) {
      final label = formatExamTag(raw);
      if (label.isNotEmpty && seen.add(label)) {
        result.add(label);
      }
    }
    return List<String>.unmodifiable(result);
  }

  /// Parses `exchange` (e.g. `d:abandoned/p:abandoned/i:abandoning/3:abandons`)
  /// into readable Chinese-labeled inflection items, safely ignoring unknown
  /// or malformed segments.
  List<WordExchangeItem> get exchangeItems {
    final trimmed = exchange.trim();
    if (trimmed.isEmpty) return const [];
    final items = <WordExchangeItem>[];
    final seenCodes = <String>{};
    for (final segment in trimmed.split('/')) {
      final sepIdx = segment.indexOf(':');
      if (sepIdx <= 0 || sepIdx >= segment.length - 1) continue;
      final code = segment.substring(0, sepIdx).trim().toLowerCase();
      final value = segment.substring(sepIdx + 1).trim();
      final label = _exchangeLabels[code];
      if (label == null || value.isEmpty) continue;
      if (seenCodes.add('$code:$value')) {
        items.add(WordExchangeItem(code: code, label: label, word: value));
      }
    }
    return List<WordExchangeItem>.unmodifiable(items);
  }

  /// Normalized multi-line Chinese translation with literal `\n` sequences resolved.
  String get normalizedTranslation =>
      translation.replaceAll(r'\n', '\n').trim();

  /// Normalized multi-line English definition with literal `\n` sequences resolved.
  String get normalizedDefinition => definition.replaceAll(r'\n', '\n').trim();

  /// First line of Chinese translation, falling back to English definition.
  String get briefTranslation {
    if (normalizedTranslation.isNotEmpty) {
      final first = normalizedTranslation
          .split('\n')
          .map((line) => line.trim())
          .firstWhere((line) => line.isNotEmpty, orElse: () => '');
      if (first.isNotEmpty) return first;
    }
    if (normalizedDefinition.isNotEmpty) {
      return normalizedDefinition
          .split('\n')
          .map((line) => line.trim())
          .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    }
    return '';
  }

  factory WordEntry.fromMap(Map<String, Object?> map) {
    final word = _safeString(map['word']).trim();
    final rawLower = _safeString(map['word_lower']).trim();
    return WordEntry(
      id: _safeInt(map['id']),
      word: word,
      wordLower: rawLower.isNotEmpty ? rawLower : word.toLowerCase(),
      phoneticUk: _safeString(map['phonetic_uk']).trim(),
      phoneticUs: _safeString(map['phonetic_us']).trim(),
      translation: _safeString(map['translation']),
      definition: _safeString(map['definition']),
      pos: _safeString(map['pos']).trim(),
      collins: _safeInt(map['collins']),
      oxford: _safeInt(map['oxford']),
      tags: _safeString(map['tags']).trim(),
      bnc: _safeInt(map['bnc']),
      frq: _safeInt(map['frq']),
      exchange: _safeString(map['exchange']).trim(),
      sentences: _decodeJsonList(
        map['sentences_json'],
        WordSentence.fromJson,
      ),
      phrases: _decodeJsonList(
        map['phrases_json'],
        WordPhrase.fromJson,
      ),
      synonyms: _decodeJsonList(
        map['synonyms_json'],
        WordSynonymGroup.fromJson,
      ),
      relWords: _decodeJsonList(
        map['rel_words_json'],
        WordRelGroup.fromJson,
      ),
      remMethod: _safeString(map['rem_method']).trim(),
      syllableWord: _safeString(map['syllable_word']).trim(),
      distractors: _decodeJsonList(
        map['distractors_json'],
        WordDistractor.fromJson,
      ),
      wordRank: map['word_rank'] == null ? null : _safeInt(map['word_rank']),
    );
  }

  static List<T> _decodeJsonList<T>(
    Object? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is! String) return const [];
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == '[]') {
      return const [];
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! List) return const [];
      final items = <T>[];
      for (final element in decoded) {
        if (element is Map) {
          try {
            items.add(fromJson(Map<String, dynamic>.from(element)));
          } catch (_) {
            // Safely skip any single malformed item.
          }
        }
      }
      return List<T>.unmodifiable(items);
    } catch (_) {
      return const [];
    }
  }
}

/// Wordbook metadata mapped strictly to `vocab.db` -> `books`.
class VocabBook {
  const VocabBook({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.wordCount,
    required this.sortOrder,
  });

  final String id;
  final String name;
  final String category;
  final String description;
  final int wordCount;
  final int sortOrder;

  factory VocabBook.fromMap(Map<String, Object?> map) {
    return VocabBook(
      id: (map['id'] as String?) ?? '',
      name: (map['name'] as String?) ?? '',
      category: (map['category'] as String?) ?? '',
      description: (map['description'] as String?) ?? '',
      wordCount: (map['word_count'] as int?) ?? 0,
      sortOrder: (map['sort_order'] as int?) ?? 0,
    );
  }
}

/// Book-to-word mapping row mapped strictly to `vocab.db` -> `book_words`.
class BookWord {
  const BookWord({
    required this.bookId,
    required this.wordId,
    required this.wordRank,
  });

  final String bookId;
  final int wordId;
  final int wordRank;

  factory BookWord.fromMap(Map<String, Object?> map) {
    return BookWord(
      bookId: (map['book_id'] as String?) ?? '',
      wordId: (map['word_id'] as int?) ?? 0,
      wordRank: (map['word_rank'] as int?) ?? 0,
    );
  }
}

/// Key-value metadata parsed from `vocab.db` -> `metadata`.
class VocabMetadata {
  const VocabMetadata({
    required this.schemaVersion,
    required this.builtAt,
    required this.totalWords,
    required this.totalBooks,
    required this.sources,
    required this.raw,
  });

  final int schemaVersion;
  final String builtAt;
  final int totalWords;
  final int totalBooks;
  final String sources;
  final Map<String, String> raw;

  factory VocabMetadata.fromRows(List<Map<String, Object?>> rows) {
    final map = <String, String>{};
    for (final row in rows) {
      final k = row['key'] as String?;
      final v = row['value'] as String?;
      if (k != null && v != null) {
        map[k] = v;
      }
    }
    return VocabMetadata(
      schemaVersion: int.tryParse(map['schema_version'] ?? '') ?? 0,
      builtAt: map['built_at'] ?? '',
      totalWords: int.tryParse(map['total_words'] ?? '') ?? 0,
      totalBooks: int.tryParse(map['total_books'] ?? '') ?? 0,
      sources: map['sources'] ?? '',
      raw: Map.unmodifiable(map),
    );
  }
}
