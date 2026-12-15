import 'dart:math' as math;

import '../library/local_library.dart';
import 'provider_contracts.dart';

enum MatchConfidence { exact, high, uncertain, none }

typedef RecordingMatch = ({
  LocalTrack? track,
  double score,
  MatchConfidence confidence,
});

RecordingVariant detectVariant(String title) {
  final lower = title.toLowerCase();
  if (RegExp(r'\b(remix|mix|rework|vip)\b').hasMatch(lower)) {
    return RecordingVariant.remix;
  }
  if (RegExp(r'\b(live|concert|unplugged|session)\b').hasMatch(lower)) {
    return RecordingVariant.live;
  }
  if (RegExp(r'\b(acoustic|stripped)\b').hasMatch(lower)) {
    return RecordingVariant.acoustic;
  }
  if (RegExp(r'\b(remaster|remastered)\b').hasMatch(lower)) {
    return RecordingVariant.remaster;
  }
  if (RegExp(r'\b(cover|tribute)\b').hasMatch(lower)) {
    return RecordingVariant.cover;
  }
  if (RegExp(r'\b(radio edit|single edit|clean edit|edit)\b').hasMatch(lower)) {
    return RecordingVariant.edit;
  }
  return RecordingVariant.studio;
}

String normalizeTrackText(String value) {
  var text = value.toLowerCase();
  text = text.replaceAll(
    RegExp(
      r'[\(\[\{]\s*(?:feat\.?|ft\.?|featuring|(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?|radio edit|single edit|explicit|clean|deluxe(?:\s+edition)?|bonus track)[^\)\]\}]*[\)\]\}]',
    ),
    ' ',
  );
  text = text.replaceAll(RegExp(r'\b(feat\.?|ft\.?|featuring)\b.*$'), ' ');
  text = text.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
  return text.trim().replaceAll(RegExp(r'\s+'), ' ');
}

bool sameCatalogRecording(CatalogItem first, CatalogItem second) {
  if (first.variant != second.variant) return false;
  if (first.isrc?.isNotEmpty == true && second.isrc?.isNotEmpty == true) {
    return first.isrc!.toUpperCase() == second.isrc!.toUpperCase();
  }
  String key(String value) =>
      value.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  final duration = first.duration;
  final otherDuration = second.duration;
  if (duration != null &&
      otherDuration != null &&
      (duration - otherDuration).inSeconds.abs() > 5) {
    return false;
  }
  return first.artist.trim().isNotEmpty &&
      key(first.artist) == key(second.artist) &&
      key(first.title) == key(second.title);
}

double scoreRecordingMatch(CatalogItem candidate, LocalTrack local) {
  if (candidate.sha256 != null && candidate.sha256 == local.id) return 1.0;

  final candVariant = candidate.variant == RecordingVariant.studio
      ? detectVariant(candidate.title)
      : candidate.variant;
  final localVariant = detectVariant(local.title);

  final candTitle = normalizeTrackText(candidate.title);
  final localTitle = normalizeTrackText(local.title);
  if (candTitle.isEmpty || localTitle.isEmpty) return 0.0;

  final titleScore = _tokenSimilarity(candTitle, localTitle);
  if (titleScore < 0.45) return 0.0;

  final candArtist = normalizeTrackText(candidate.artist);
  final localArtist = normalizeTrackText(local.artist);
  final artistScore = candArtist.isEmpty || localArtist.isEmpty
      ? 0.5
      : _tokenSimilarity(candArtist, localArtist);

  var durationScore = 0.7;
  if (candidate.duration != null && local.duration != null) {
    final diffMs = (candidate.duration! - local.duration!).inMilliseconds.abs();
    if (diffMs <= 2000) {
      durationScore = 1.0;
    } else if (diffMs <= 6000) {
      durationScore = 0.75;
    } else if (diffMs <= 15000) {
      durationScore = 0.35;
    } else {
      durationScore = 0.0;
    }
  }

  final variantPenalty = candVariant == localVariant
      ? 0.0
      : _isRemasterPair(candVariant, localVariant)
      ? 0.05
      : 0.30;
  final raw =
      (titleScore * 0.52) +
      (artistScore * 0.33) +
      (durationScore * 0.15) -
      variantPenalty;
  return raw.clamp(0.0, 1.0);
}

bool _isRemasterPair(RecordingVariant a, RecordingVariant b) =>
    (a == RecordingVariant.studio && b == RecordingVariant.remaster) ||
    (a == RecordingVariant.remaster && b == RecordingVariant.studio);

RecordingMatch findBestLocalMatch(
  CatalogItem candidate,
  List<LocalTrack> localTracks,
) {
  if (candidate.sha256 case final sha?) {
    for (final track in localTracks) {
      if (track.id == sha) {
        return (track: track, score: 1.0, confidence: MatchConfidence.exact);
      }
    }
  }
  LocalTrack? best;
  var bestScore = 0.0;
  for (final track in localTracks) {
    final score = scoreRecordingMatch(candidate, track);
    if (score > bestScore) {
      bestScore = score;
      best = track;
    }
  }
  if (best == null || bestScore < 0.6) {
    return (track: null, score: bestScore, confidence: MatchConfidence.none);
  }
  final confidence = bestScore >= 0.86
      ? MatchConfidence.high
      : MatchConfidence.uncertain;
  return (track: best, score: bestScore, confidence: confidence);
}

double _tokenSimilarity(String a, String b) {
  if (a == b) return 1.0;
  final first = a.split(' ').toSet();
  final second = b.split(' ').toSet();
  if (first.isEmpty || second.isEmpty) return 0.0;
  final overlap = first.intersection(second).length;
  final union = math.max(first.length, second.length);
  return overlap / union;
}

double fuzzyTextScore(String query, String target) {
  final q = normalizeTrackText(query);
  final t = normalizeTrackText(target);
  if (q.isEmpty || t.isEmpty) return 0.0;
  if (t == q) return 1.0;
  if (t.startsWith(q)) return 0.97;
  if (t.contains(q)) return 0.93;

  final qTokens = q.split(' ');
  final tTokens = t.split(' ');
  var tokenTotal = 0.0;
  for (final qt in qTokens) {
    var best = 0.0;
    for (final tt in tTokens) {
      best = math.max(best, _fuzzyTokenPair(qt, tt));
      if (best >= 0.99) break;
    }
    tokenTotal += best;
  }
  final avgToken = tokenTotal / qTokens.length;
  final wholeBigram = _bigramSimilarity(
    q.replaceAll(' ', ''),
    t.replaceAll(' ', ''),
  );
  return math.max(avgToken, wholeBigram * 0.95).clamp(0.0, 1.0);
}

double scoreTrackQuery(
  String query, {
  required String title,
  String artist = '',
  String album = '',
}) {
  final titleScore = fuzzyTextScore(query, title);
  final artistScore = artist.isEmpty ? 0.0 : fuzzyTextScore(query, artist);
  final albumScore = album.isEmpty ? 0.0 : fuzzyTextScore(query, album);
  final combined = fuzzyTextScore(
    query,
    [title, artist, album].where((part) => part.isNotEmpty).join(' '),
  );
  return math
      .max(
        titleScore,
        math.max(
          combined * 0.98,
          math.max(artistScore * 0.92, albumScore * 0.85),
        ),
      )
      .clamp(0.0, 1.0);
}

double scoreCatalogRelevance(String query, CatalogItem item) {
  final text = scoreTrackQuery(
    query,
    title: item.title,
    artist: item.artist,
    album: item.album,
  );
  final bonus = switch (item.source) {
    ProviderSource.opensubsonic ||
    ProviderSource.audius ||
    ProviderSource.internetArchive ||
    ProviderSource.youtube => 0.04,
    ProviderSource.itunes => 0.01,
    ProviderSource.musicbrainz => -0.08,
    ProviderSource.jiosaavn =>
      normalizeTrackText(query) == normalizeTrackText(item.title) ? 0.08 : 0.0,
    ProviderSource.local || ProviderSource.cloud => 0.02,
  };
  return (text + bonus).clamp(0.0, 1.1);
}

List<String> querySpellingFallbacks(String query) {
  final normalized = query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.isEmpty) return const [];
  final candidates = <String>{};
  final collapsed = normalized.replaceAllMapped(
    RegExp(r'([a-z])\1+'),
    (m) => m.group(1)!,
  );
  if (collapsed != normalized && collapsed.length >= 2) {
    candidates.add(collapsed);
  }
  final phonetic = collapsed
      .replaceAll('ph', 'f')
      .replaceAll('ite', 'ight')
      .replaceAll('ck', 'k');
  if (phonetic != normalized && phonetic != collapsed && phonetic.length >= 2) {
    candidates.add(phonetic);
  }
  return candidates.toList(growable: false);
}

double _fuzzyTokenPair(String a, String b) {
  if (a == b) return 1.0;
  if (b.startsWith(a) && a.length >= 2) return 0.92;
  if (b.contains(a) && a.length >= 3) return 0.85;
  final maxLen = math.max(a.length, b.length);
  if (maxLen == 0) return 0.0;

  final editSim = 1.0 - (_damerauLevenshtein(a, b) / maxLen);
  final bigram = _bigramSimilarity(a, b);
  final skelA = _consonantSkeleton(a);
  final skelB = _consonantSkeleton(b);
  var skelSim = 0.0;
  if (skelA.isNotEmpty && skelB.isNotEmpty) {
    final skelMax = math.max(skelA.length, skelB.length);
    skelSim = (1.0 - (_damerauLevenshtein(skelA, skelB) / skelMax)) * 0.90;
  }
  return math.max(editSim, math.max(bigram, skelSim)).clamp(0.0, 1.0);
}

String _consonantSkeleton(String word) {
  if (word.isEmpty) return '';
  final first = word[0];
  final rest = word
      .substring(1)
      .replaceAll(RegExp(r'[aeiouy]'), '')
      .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);
  return '$first$rest';
}

double _bigramSimilarity(String a, String b) {
  if (a.length < 2 || b.length < 2) return a == b ? 1.0 : 0.0;
  final aPairs = <String>{
    for (var i = 0; i < a.length - 1; i++) a.substring(i, i + 2),
  };
  final bPairs = <String>{
    for (var i = 0; i < b.length - 1; i++) b.substring(i, i + 2),
  };
  final overlap = aPairs.intersection(bPairs).length;
  return (2.0 * overlap) / (aPairs.length + bPairs.length);
}

int _damerauLevenshtein(String a, String b) {
  final n = a.length;
  final m = b.length;
  if (n == 0) return m;
  if (m == 0) return n;
  final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = 0; i <= n; i++) {
    dp[i][0] = i;
  }
  for (var j = 0; j <= m; j++) {
    dp[0][j] = j;
  }
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      var best = math.min(
        dp[i - 1][j] + 1,
        math.min(dp[i][j - 1] + 1, dp[i - 1][j - 1] + cost),
      );
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
        best = math.min(best, dp[i - 2][j - 2] + cost);
      }
      dp[i][j] = best;
    }
  }
  return dp[n][m];
}
