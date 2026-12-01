/// 曲・アルバム・アーティスト・プレイリストのデータ型。
library;

const unknownArtist = '不明なアーティスト';
const unknownAlbum = '不明なアルバム';

class Song {
  final int id;
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final String genre;
  final String path;
  final int albumId;
  final int durationMs;
  final int track;
  final int disc;
  final int year;
  final int dateAdded;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.genre,
    required this.path,
    required this.albumId,
    required this.durationMs,
    required this.track,
    required this.disc,
    required this.year,
    required this.dateAdded,
  });

  factory Song.fromMap(Map<dynamic, dynamic> m) {
    String s(String k) => (m[k] as String?)?.trim() ?? '';
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    String clean(String v, String fallback) =>
        (v.isEmpty || v == '<unknown>') ? fallback : v;

    final rawTrack = n('track');
    final path = s('path');
    var title = s('title');
    if (title.isEmpty) {
      final name = path.split('/').last;
      final dot = name.lastIndexOf('.');
      title = dot > 0 ? name.substring(0, dot) : name;
    }
    return Song(
      id: n('id'),
      title: title,
      artist: clean(s('artist'), unknownArtist),
      album: clean(s('album'), unknownAlbum),
      albumArtist: clean(s('albumArtist'), ''),
      genre: s('genre'),
      path: path,
      albumId: n('albumId'),
      durationMs: n('duration'),
      track: rawTrack % 1000,
      disc: rawTrack ~/ 1000,
      year: n('year'),
      dateAdded: n('dateAdded'),
    );
  }

  Uri get uri => Uri.parse('content://media/external/audio/media/$id');

  /// アルバムの並び・表示で使うアーティスト名
  String get displayAlbumArtist =>
      albumArtist.isNotEmpty ? albumArtist : artist;

  Duration get duration => Duration(milliseconds: durationMs);
}

class Album {
  final int id;
  final String title;
  final String artist;
  final List<Song> songs;

  Album({required this.id, required this.title, required this.artist})
      : songs = [];

  int get year =>
      songs.fold(0, (y, s) => s.year > y ? s.year : y);

  int get latestAdded =>
      songs.fold(0, (t, s) => s.dateAdded > t ? s.dateAdded : t);

  Duration get totalDuration =>
      songs.fold(Duration.zero, (d, s) => d + s.duration);

  Song get firstSong => songs.first;

  String get genre {
    for (final s in songs) {
      if (s.genre.isNotEmpty) return s.genre;
    }
    return '';
  }
}

class Artist {
  final String name;
  final List<Album> albums = [];
  final List<Song> songs = [];

  Artist(this.name);
}

class Playlist {
  final String id;
  String name;
  final List<int> songIds;
  final int createdAt;

  Playlist({
    required this.id,
    required this.name,
    required this.songIds,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songIds': songIds,
        'createdAt': createdAt,
      };

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'プレイリスト',
        songIds: ((j['songIds'] as List?) ?? [])
            .map((e) => (e as num).toInt())
            .toList(),
        createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
      );
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$s';
  return '$m:$s';
}

String formatTotal(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h > 0) return '$h時間$m分';
  return '${d.inMinutes}分';
}
