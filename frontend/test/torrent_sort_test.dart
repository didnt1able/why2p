import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/torrent_sort.dart';

List<Map<String, dynamic>> sampleTorrents() => [
  {
    'id': 'demo',
    'name': 'I2P Guide',
    'size': 1048576,
    'progress': 42,
    'downSpeed': 12000,
    'upSpeed': 4000,
    'ratio': 0.2,
    'peers': 3,
    'state': 'downloading',
  },
  {
    'id': 'demo-update',
    'name': 'I2P Update 2.5.1',
    'size': 18633181,
    'progress': 18,
    'downSpeed': 24000,
    'upSpeed': 1500,
    'ratio': 0.1,
    'peers': 11,
    'state': 'downloading',
  },
  {
    'id': 'demo-seed',
    'name': 'Desktop notes',
    'size': 32768,
    'progress': 100,
    'downSpeed': 0,
    'upSpeed': 800,
    'ratio': 1.4,
    'peers': 2,
    'state': 'seeding',
  },
  {
    'id': 'demo-paused',
    'name': 'Router handbook',
    'size': 5242880,
    'progress': 67,
    'downSpeed': 0,
    'upSpeed': 0,
    'ratio': 0.3,
    'peers': 0,
    'state': 'paused',
  },
];

List<String> ids(List<Map<String, dynamic>> items) => [
  for (final item in items) '${item['id']}',
];

void main() {
  test('keeps backend order until the user picks another sort', () {
    final sorted = filterAndSortTorrents(
      torrents: sampleTorrents(),
      query: '',
      sort: TorrentSortField.added,
      reverse: false,
    );
    expect(ids(sorted), ['demo', 'demo-update', 'demo-seed', 'demo-paused']);
  });

  test('sorts by name, progress, and status', () {
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.name,
          reverse: false,
        ),
      ),
      ['demo-seed', 'demo', 'demo-update', 'demo-paused'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.progress,
          reverse: false,
        ),
      ),
      ['demo-seed', 'demo-paused', 'demo', 'demo-update'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.status,
          reverse: false,
        ),
      ),
      ['demo', 'demo-update', 'demo-seed', 'demo-paused'],
    );
  });

  test('sorts by size, peers, speeds, and ratio', () {
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.size,
          reverse: false,
        ),
      ),
      ['demo-update', 'demo-paused', 'demo', 'demo-seed'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.peers,
          reverse: false,
        ),
      ),
      ['demo-update', 'demo', 'demo-seed', 'demo-paused'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.download,
          reverse: false,
        ),
      ),
      ['demo-update', 'demo', 'demo-seed', 'demo-paused'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.upload,
          reverse: false,
        ),
      ),
      ['demo', 'demo-update', 'demo-seed', 'demo-paused'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.ratio,
          reverse: false,
        ),
      ),
      ['demo-seed', 'demo-paused', 'demo', 'demo-update'],
    );
  });

  test('reverses the current sort order', () {
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.name,
          reverse: true,
        ),
      ),
      ['demo-paused', 'demo-update', 'demo', 'demo-seed'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.progress,
          reverse: true,
        ),
      ),
      ['demo-update', 'demo', 'demo-paused', 'demo-seed'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: '',
          sort: TorrentSortField.added,
          reverse: true,
        ),
      ),
      ['demo-paused', 'demo-seed', 'demo-update', 'demo'],
    );
  });

  test('filters by name before sorting', () {
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: 'I2P',
          sort: TorrentSortField.progress,
          reverse: false,
        ),
      ),
      ['demo', 'demo-update'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: 'guide',
          sort: TorrentSortField.name,
          reverse: true,
        ),
      ),
      ['demo'],
    );
    expect(
      ids(
        filterAndSortTorrents(
          torrents: sampleTorrents(),
          query: 'notes',
          sort: TorrentSortField.status,
          reverse: false,
        ),
      ),
      ['demo-seed'],
    );
  });

  test('exposes a label for every sort choice', () {
    expect(torrentSortChoices, hasLength(9));
    for (final field in torrentSortChoices) {
      expect(torrentSortLabel(field), isNotEmpty);
      expect(torrentSortKey(field), isNotEmpty);
      expect(torrentSortDirectionHint(field, false), isNotEmpty);
      expect(torrentSortDirectionHint(field, true), isNotEmpty);
    }
  });
}
