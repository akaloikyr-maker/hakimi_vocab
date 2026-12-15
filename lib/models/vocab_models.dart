import 'dart:convert';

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
      en: (json['en'] as String?) ?? '',
      cn: (json['cn'] as String?) ?? '',
      source: (json['source'] as String?) ?? '',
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
      en: (json['en'] as String?) ?? '',
      cn: (json['cn'] as String?) ?? '',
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
        ? rawWords.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    return WordSynonymGroup(
      pos: (json['pos'] as String?) ?? '',
      tran: (json['tran'] as String?) ?? '',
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
      word: (json['word'] as String?) ?? '',
      tran: (json['tran'] as String?) ?? '',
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
    final items = rawWords is List
        ? rawWords
            .whereType<Map<String, dynamic>>()
            .map(WordRelItem.fromJson)
            .toList()
        : const <WordRelItem>[];
    return WordRelGroup(
      pos: (json['pos'] as String?) ?? '',
      words: items,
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
      word: (json['word'] as String?) ?? '',
      translation: (json['translation'] as String?) ?? '',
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

  /// Exam tags split into a list (e.g. `['cet4', 'cet6', 'ky']`).
  List<String> get tagList =>
      tags.isEmpty ? const [] : tags.split(' ').where((t) => t.isNotEmpty).toList();

  /// First line of Chinese translation, falling back to English definition.
  String get briefTranslation {
    if (translation.isNotEmpty) {
      final first = translation.split('\n').first.trim();
      if (first.isNotEmpty) return first;
    }
    if (definition.isNotEmpty) {
      return definition.split('\n').first.trim();
    }
    return '';
  }

  factory WordEntry.fromMap(Map<String, Object?> map) {
    return WordEntry(
      id: (map['id'] as int?) ?? 0,
      word: (map['word'] as String?) ?? '',
      wordLower: (map['word_lower'] as String?) ?? '',
      phoneticUk: (map['phonetic_uk'] as String?) ?? '',
      phoneticUs: (map['phonetic_us'] as String?) ?? '',
      translation: (map['translation'] as String?) ?? '',
      definition: (map['definition'] as String?) ?? '',
      pos: (map['pos'] as String?) ?? '',
      collins: (map['collins'] as int?) ?? 0,
      oxford: (map['oxford'] as int?) ?? 0,
      tags: (map['tags'] as String?) ?? '',
      bnc: (map['bnc'] as int?) ?? 0,
      frq: (map['frq'] as int?) ?? 0,
      exchange: (map['exchange'] as String?) ?? '',
      sentences: _decodeJsonList(
        map['sentences_json'] as String?,
        WordSentence.fromJson,
      ),
      phrases: _decodeJsonList(
        map['phrases_json'] as String?,
        WordPhrase.fromJson,
      ),
      synonyms: _decodeJsonList(
        map['synonyms_json'] as String?,
        WordSynonymGroup.fromJson,
      ),
      relWords: _decodeJsonList(
        map['rel_words_json'] as String?,
        WordRelGroup.fromJson,
      ),
      remMethod: (map['rem_method'] as String?) ?? '',
      syllableWord: (map['syllable_word'] as String?) ?? '',
      distractors: _decodeJsonList(
        map['distractors_json'] as String?,
        WordDistractor.fromJson,
      ),
      wordRank: map['word_rank'] as int?,
    );
  }

  static List<T> _decodeJsonList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null || raw.isEmpty || raw == '[]') {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(fromJson)
          .toList(growable: false);
    } on FormatException {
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
