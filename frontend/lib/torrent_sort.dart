enum TorrentSortField {
  added,
  name,
  progress,
  status,
  size,
  peers,
  download,
  upload,
  ratio,
}

const torrentSortChoices = <TorrentSortField>[
  TorrentSortField.added,
  TorrentSortField.name,
  TorrentSortField.progress,
  TorrentSortField.status,
  TorrentSortField.size,
  TorrentSortField.peers,
  TorrentSortField.download,
  TorrentSortField.upload,
  TorrentSortField.ratio,
];

String torrentSortLabel(TorrentSortField field) {
  switch (field) {
    case TorrentSortField.added:
      return 'Added';
    case TorrentSortField.name:
      return 'Name';
    case TorrentSortField.progress:
      return 'Progress';
    case TorrentSortField.status:
      return 'Status';
    case TorrentSortField.size:
      return 'Size';
    case TorrentSortField.peers:
      return 'Peers';
    case TorrentSortField.download:
      return 'Download';
    case TorrentSortField.upload:
      return 'Upload';
    case TorrentSortField.ratio:
      return 'Ratio';
  }
}

String torrentSortKey(TorrentSortField field) {
  switch (field) {
    case TorrentSortField.added:
      return 'added';
    case TorrentSortField.name:
      return 'name';
    case TorrentSortField.progress:
      return 'progress';
    case TorrentSortField.status:
      return 'status';
    case TorrentSortField.size:
      return 'size';
    case TorrentSortField.peers:
      return 'peers';
    case TorrentSortField.download:
      return 'download';
    case TorrentSortField.upload:
      return 'upload';
    case TorrentSortField.ratio:
      return 'ratio';
  }
}

String torrentSortDirectionHint(TorrentSortField field, bool reverse) {
  switch (field) {
    case TorrentSortField.added:
      return reverse ? 'Newest first' : 'Oldest first';
    case TorrentSortField.name:
      return reverse ? 'Z to A' : 'A to Z';
    case TorrentSortField.status:
      return reverse ? 'Paused first' : 'Active first';
    case TorrentSortField.progress:
    case TorrentSortField.size:
    case TorrentSortField.peers:
    case TorrentSortField.download:
    case TorrentSortField.upload:
    case TorrentSortField.ratio:
      return reverse ? 'Low to high' : 'High to low';
  }
}

List<Map<String, dynamic>> filterAndSortTorrents({
  required List<Map<String, dynamic>> torrents,
  required String query,
  required TorrentSortField sort,
  required bool reverse,
}) {
  final needle = query.trim().toLowerCase();
  final visible = <Map<String, dynamic>>[
    for (final item in torrents)
      if (needle.isEmpty ||
          '${item['name'] ?? ''}'.toLowerCase().contains(needle))
        item,
  ];
  if (sort == TorrentSortField.added) {
    return reverse ? visible.reversed.toList() : visible;
  }
  final indexed = <(int, Map<String, dynamic>)>[
    for (var i = 0; i < visible.length; i++) (i, visible[i]),
  ];
  indexed.sort((a, b) {
    final cmp = _compareTorrents(a.$2, b.$2, sort);
    final directed = reverse ? -cmp : cmp;
    if (directed != 0) return directed;
    return a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

int _compareTorrents(
  Map<String, dynamic> a,
  Map<String, dynamic> b,
  TorrentSortField sort,
) {
  switch (sort) {
    case TorrentSortField.added:
      return 0;
    case TorrentSortField.name:
      return _nameOf(a).compareTo(_nameOf(b));
    case TorrentSortField.progress:
      return _numOf(b['progress']).compareTo(_numOf(a['progress']));
    case TorrentSortField.status:
      return _statusRank(a).compareTo(_statusRank(b));
    case TorrentSortField.size:
      return _numOf(b['size']).compareTo(_numOf(a['size']));
    case TorrentSortField.peers:
      return _numOf(b['peers']).compareTo(_numOf(a['peers']));
    case TorrentSortField.download:
      return _numOf(b['downSpeed']).compareTo(_numOf(a['downSpeed']));
    case TorrentSortField.upload:
      return _numOf(b['upSpeed']).compareTo(_numOf(a['upSpeed']));
    case TorrentSortField.ratio:
      return _numOf(b['ratio']).compareTo(_numOf(a['ratio']));
  }
}

String _nameOf(Map<String, dynamic> item) =>
    '${item['name'] ?? item['id'] ?? ''}'.toLowerCase();

double _numOf(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}

int _statusRank(Map<String, dynamic> item) {
  switch ('${item['state'] ?? ''}'.toLowerCase()) {
    case 'downloading':
      return 0;
    case 'checking':
      return 1;
    case 'seeding':
      return 2;
    case 'paused':
      return 3;
    case '':
    case 'idle':
      return 4;
    default:
      return 5;
  }
}
