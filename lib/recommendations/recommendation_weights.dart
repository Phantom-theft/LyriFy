/// Tunable weights for the deterministic Home recommendation engine (M4.8).
///
/// Keep all magic numbers here so ranking can be adjusted without touching
/// pipeline code. Not an ML model — a YouTube-style heuristic scorer.
class RecommendationWeights {
  const RecommendationWeights({
    this.popularity = 10,
    this.recentlyPlayed = 10,
    this.frequentArtist = 20,
    this.moderateArtist = 10,
    this.searchAffinity = 15,
    this.downloadedSong = 20,
    this.downloadedArtist = 12,
    this.similarArtist = 12,
    this.similarTitle = 8,
    this.exploration = 5,
    this.veryRecentPlayPenalty = -18,
    this.recentPlayPenalty = -8,
    this.recentlyShownPenalty = -14,
    this.frequentArtistMinPlays = 3,
    this.moderateArtistMinPlays = 2,
    this.veryRecentPlayWindow = const Duration(minutes: 30),
    this.recentPlayWindow = const Duration(hours: 6),
    this.maxPerArtistInBatch = 2,
    this.personalizedShare = 0.60,
    this.popularShare = 0.25,
    this.explorationShare = 0.15,
  });

  final int popularity;
  final int recentlyPlayed;
  final int frequentArtist;
  final int moderateArtist;
  final int searchAffinity;
  final int downloadedSong;
  final int downloadedArtist;
  final int similarArtist;
  final int similarTitle;
  final int exploration;
  final int veryRecentPlayPenalty;
  final int recentPlayPenalty;
  final int recentlyShownPenalty;

  final int frequentArtistMinPlays;
  final int moderateArtistMinPlays;
  final Duration veryRecentPlayWindow;
  final Duration recentPlayWindow;
  final int maxPerArtistInBatch;

  /// Soft mix targets used when injecting exploration/popular after ranking.
  final double personalizedShare;
  final double popularShare;
  final double explorationShare;

  static const RecommendationWeights defaults = RecommendationWeights();
}
