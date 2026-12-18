import 'package:flutter/foundation.dart';

/// Pairs a stable voice clip identifier (e.g. `'home_01'`, `'hiss_01'`,
/// `'cheer_01'`) with its exact displayed dialogue copy so UI text and voice
/// playback always stay 1:1 synchronized.
@immutable
class VoiceLine {
  const VoiceLine({
    required this.id,
    required this.text,
  });

  final String id;
  final String text;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VoiceLine && other.id == id && other.text == text;
  }

  @override
  int get hashCode => Object.hash(id, text);

  @override
  String toString() => 'VoiceLine(id: $id, text: $text)';
}

/// Metadata describing either the built-in silent/default voice mode or an
/// imported local voice pack stored under `<appDocs>/voice_packs/<id>/`.
@immutable
class VoicePackInfo {
  const VoicePackInfo({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.isBuiltIn,
    this.directoryPath,
    this.audioCount = 0,
  });

  final String id;
  final String name;
  final String subtitle;
  final bool isBuiltIn;
  final String? directoryPath;
  final int audioCount;

  bool get isDefault => id == VoicePacks.defaultSilentId;

  VoicePackInfo copyWith({
    String? id,
    String? name,
    String? subtitle,
    bool? isBuiltIn,
    String? directoryPath,
    bool clearDirectoryPath = false,
    int? audioCount,
  }) {
    return VoicePackInfo(
      id: id ?? this.id,
      name: name ?? this.name,
      subtitle: subtitle ?? this.subtitle,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      directoryPath:
          clearDirectoryPath ? null : (directoryPath ?? this.directoryPath),
      audioCount: audioCount ?? this.audioCount,
    );
  }

  Map<String, Object?> toManifestJson() {
    return <String, Object?>{
      'format': VoicePacks.packFormatV1,
      'id': id,
      'name': name,
      'subtitle': subtitle,
    };
  }

  static VoicePackInfo? fromManifestJson(
    Map<String, Object?> json, {
    required String fallbackId,
    required String directoryPath,
    required int audioCount,
  }) {
    final rawId = (json['id'] as String?)?.trim() ?? '';
    final effectiveId = rawId.isNotEmpty
        ? VoicePacks.sanitizePackId(rawId, fallback: fallbackId)
        : VoicePacks.sanitizePackId(fallbackId);
    final rawName = (json['name'] as String?)?.trim() ?? '';
    final effectiveName = rawName.isNotEmpty ? rawName : effectiveId;
    final rawSubtitle = (json['subtitle'] as String?)?.trim() ?? '';
    final effectiveSubtitle =
        rawSubtitle.isNotEmpty ? rawSubtitle : '本地导入音色包';

    return VoicePackInfo(
      id: effectiveId,
      name: effectiveName,
      subtitle: effectiveSubtitle,
      isBuiltIn: false,
      directoryPath: directoryPath,
      audioCount: audioCount,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VoicePackInfo &&
        other.id == id &&
        other.name == name &&
        other.subtitle == subtitle &&
        other.isBuiltIn == isBuiltIn &&
        other.directoryPath == directoryPath &&
        other.audioCount == audioCount;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        subtitle,
        isBuiltIn,
        directoryPath,
        audioCount,
      );

  @override
  String toString() =>
      'VoicePackInfo(id: $id, name: $name, isBuiltIn: $isBuiltIn, audioCount: $audioCount)';
}

/// Raw audio payload used when importing multiple audio files into a local
/// voice pack without depending directly on platform file-picker handles.
@immutable
class VoicePackAudioInput {
  const VoicePackAudioInput({
    required this.fileName,
    required this.bytes,
  });

  final String fileName;
  final Uint8List bytes;
}

/// Exception thrown when an imported `.hkvpack` archive or audio selection is
/// malformed, unsupported, or contains no usable audio clips.
class VoicePackImportException implements Exception {
  const VoicePackImportException(this.message);

  final String message;

  @override
  String toString() => 'VoicePackImportException: $message';
}

/// Shared constants, built-in voice pack definitions, and ID normalization
/// helpers for the HakimiVocab voice pack system.
abstract final class VoicePacks {
  static const String defaultSilentId = 'default_silent';
  static const String packFormatV1 = 'hakimi_voice_pack_v1';
  static const String packFileExtension = 'hkvpack';

  /// Supported local audio extensions in lookup priority order.
  static const List<String> supportedAudioExtensions = <String>[
    'mp3',
    'wav',
    'm4a',
  ];

  static const VoicePackInfo defaultSilent = VoicePackInfo(
    id: defaultSilentId,
    name: '默认静音/主题原声',
    subtitle: '静谧背词 · 仅尝试主题自带短音效',
    isBuiltIn: true,
    directoryPath: null,
    audioCount: 0,
  );

  static final RegExp _voiceIdPattern = RegExp(r'^[a-z0-9_]+$');

  /// Formats a canonical home-tap voice ID (e.g. `home_01`).
  static String homeLineId(int oneBasedIndex) =>
      'home_${oneBasedIndex.toString().padLeft(2, '0')}';

  /// Formats a canonical sleeping-cat hiss voice ID (e.g. `hiss_01`).
  static String hissLineId(int oneBasedIndex) =>
      'hiss_${oneBasedIndex.toString().padLeft(2, '0')}';

  /// Formats a canonical session-summary cheer voice ID (e.g. `cheer_01`).
  static String cheerLineId(int oneBasedIndex) =>
      'cheer_${oneBasedIndex.toString().padLeft(2, '0')}';

  /// Returns `true` when [voiceId] is a safe lowercase alphanumeric/underscore
  /// identifier with no path separators or traversal segments.
  static bool isValidVoiceId(String voiceId) {
    final normalized = voiceId.trim().toLowerCase();
    return normalized.isNotEmpty && _voiceIdPattern.hasMatch(normalized);
  }

  /// Normalizes any raw pack identifier into a safe directory-friendly slug,
  /// never colliding with [defaultSilentId].
  static String sanitizePackId(
    String? raw, {
    String? fallback,
  }) {
    final cleaned = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
    if (cleaned.isNotEmpty && cleaned != defaultSilentId) {
      return cleaned.length <= 48 ? cleaned : cleaned.substring(0, 48);
    }

    final fallbackCleaned = (fallback ?? '')
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
    if (fallbackCleaned.isNotEmpty && fallbackCleaned != defaultSilentId) {
      return fallbackCleaned.length <= 48
          ? fallbackCleaned
          : fallbackCleaned.substring(0, 48);
    }

    return 'voice_${DateTime.now().millisecondsSinceEpoch}';
  }

  /// Generates a unique pack ID not present in [existingIds].
  static String generateUniquePackId(
    String? preferredRaw, {
    required Set<String> existingIds,
  }) {
    final base = sanitizePackId(preferredRaw);
    if (!existingIds.contains(base) && base != defaultSilentId) {
      return base;
    }
    var suffix = 2;
    while (existingIds.contains('${base}_$suffix')) {
      suffix++;
    }
    return '${base}_$suffix';
  }
}
