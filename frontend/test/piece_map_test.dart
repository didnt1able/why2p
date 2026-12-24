import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i2pd_desktop/app_controller.dart';
import 'package:i2pd_desktop/main.dart';
import 'package:i2pd_desktop/piece_map.dart';
import 'package:i2pd_desktop/theme.dart';
import 'package:material_ui/material_ui.dart';

List<bool> _haveFromPattern(int count, bool Function(int index) held) {
  return [for (var i = 0; i < count; i++) held(i)];
}

Future<void> _loadScreenshotFonts() async {
  Future<void> load(String family, String path) async {
    final bytes = File(path).readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
    await loader.load();
  }

  const fonts = '/home/ubuntu/flutter/bin/cache/artifacts/material_fonts';
  await load('Roboto', '$fonts/Roboto-Regular.ttf');
  await load('Roboto', '$fonts/Roboto-Medium.ttf');
  await load('Roboto', '$fonts/Roboto-Bold.ttf');
  await load('MaterialIcons', '$fonts/MaterialIcons-Regular.otf');
}

Future<void> _openNavTorrents(WidgetTester tester) async {
  final nav = find.byKey(const Key('nav-torrents'));
  if (nav.evaluate().isEmpty || nav.hitTestable().evaluate().isEmpty) {
    final lists = find.byType(ListView);
    if (lists.evaluate().isNotEmpty) {
      await tester.drag(lists.first, const Offset(0, -480));
      await tester.pump();
    }
  }
  await tester.ensureVisible(find.byKey(const Key('nav-torrents')));
  await tester.tap(find.byKey(const Key('nav-torrents')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _openPiecesTab(WidgetTester tester) async {
  final tab = find.byKey(const Key('torrent-tab-pieces'));
  expect(tab, findsOneWidget);
  await tester.ensureVisible(tab);
  await tester.pump();
  await tester.tap(tab);
  await tester.pump();
}

Future<void> _openTorrents(
  WidgetTester tester,
  AppController controller, {
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('piece-map-shot'),
      child: I2pdDesktopApp(controller: controller),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await _openNavTorrents(tester);
}

void _expectNoOverflow(WidgetTester tester, String label) {
  final errors = <Object>[];
  dynamic ex;
  while ((ex = tester.takeException()) != null) {
    errors.add(ex);
  }
  expect(errors, isEmpty, reason: '$label overflowed: $errors');
}

void main() {
  test('decodePieceBitfield reads non-contiguous MSB-first bits', () {
    // 0b10110010 0b01000000 => pieces 0,2,3,6,9 held out of 10.
    final bits = decodePieceBitfield('b240', 10);
    expect(bits, [
      true,
      false,
      true,
      true,
      false,
      false,
      true,
      false,
      false,
      true,
    ]);
    expect(bits.where((bit) => bit).length, 5);
    // Sequential held-count would have marked 0..4, which this bitfield does not.
    expect(bits[1], isFalse);
    expect(bits[4], isFalse);
  });

  test('parseActivePieces sorts, deduplicates, and accepts alias keys', () {
    expect(
      parseActivePieces({
        'activePieces': [7, 2, 7, 2, 9],
      }),
      [2, 7, 9],
    );
    expect(
      parseActivePieces({
        'downloading_pieces': [4, 1],
      }),
      [1, 4],
    );
  });

  test('bucketPieces aggregates small and 10,000+ piece torrents', () {
    final small = _haveFromPattern(10, (i) => i.isEven);
    final smallBuckets = bucketPieces(
      have: small,
      active: const [1, 3],
      columns: 10,
    );
    expect(smallBuckets, hasLength(10));
    expect(smallBuckets[0].fullyDone, isTrue);
    expect(smallBuckets[1].active, 1);
    expect(smallBuckets[1].done, 0);

    final largeHave = _haveFromPattern(12000, (i) => i < 8000 && i % 3 != 0);
    final largeBuckets = bucketPieces(
      have: largeHave,
      active: const [8001, 8002, 11999],
      columns: 400,
    );
    expect(largeBuckets, hasLength(400));
    expect(largeBuckets.first.start, 0);
    expect(largeBuckets.last.end, 12000);
    final covered = largeBuckets.fold<int>(0, (sum, bucket) => sum + bucket.total);
    expect(covered, 12000);
    expect(largeBuckets.any((bucket) => bucket.partial), isTrue);
    expect(largeBuckets.any((bucket) => bucket.active > 0), isTrue);
    expect(
      pieceBucketTooltip(largeBuckets.first),
      contains('Pieces'),
    );
  });

  testWidgets('piece map renders real bitfield, active pieces, and stays 28px', (
    tester,
  ) async {
    final have = _haveFromPattern(16, (i) => i == 0 || i == 2 || i == 5 || i == 9);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 640,
            child: PieceMapView(
              pieces: {
                'count': 16,
                'pieceLength': 262144,
                'have': 4,
                'bitfield': encodePieceBitfield(have),
                'activePieces': [1, 3],
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('torrent-piece-map')), findsOneWidget);
    expect(find.byKey(const Key('torrent-piece-map-bar')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('torrent-piece-map-bar'))).height,
      kPieceMapBarHeight,
    );
    expect(find.textContaining('4 / 16 pieces'), findsOneWidget);
    expect(find.textContaining('2 downloading'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Partial'), findsOneWidget);
    expect(find.text('Downloading'), findsOneWidget);
    expect(find.text('Missing'), findsOneWidget);
    expect(find.text('#0'), findsOneWidget);
    expect(find.text('#15'), findsOneWidget);

    final bar = find.byKey(const Key('torrent-piece-map-bar'));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getTopLeft(bar) + const Offset(8, 14));
    await tester.pump();
    expect(find.byKey(const Key('torrent-piece-map-hover')), findsOneWidget);
    expect(find.textContaining('Piece #'), findsOneWidget);
  });

  testWidgets('piece map stays overflow-free in all torrents layouts', (
    tester,
  ) async {
    for (final size in const [Size(1280, 800), Size(820, 680)]) {
      for (final layout in const ['classic', 'side', 'rail']) {
        final controller = AppController(demo: true);
        await controller.boot();
        controller.setTheme(ThemeMode.dark);
        controller.setTorrentsLayout(layout);
        await _openTorrents(tester, controller, size: size);
        _expectNoOverflow(tester, '$layout $size before pieces');

        if (layout == 'side') {
          expect(find.byKey(const Key('torrent-piece-map-bar')), findsWidgets);
        } else {
          await _openPiecesTab(tester);
          expect(find.byKey(const Key('torrent-piece-map-bar')), findsOneWidget);
          expect(
            tester.getSize(find.byKey(const Key('torrent-piece-map-bar'))).height,
            kPieceMapBarHeight,
          );
        }
        _expectNoOverflow(tester, '$layout $size pieces');
        final bar = find.byKey(const Key('torrent-piece-map-bar')).first;
        expect(tester.getSize(bar).height, kPieceMapBarHeight);
        final rect = tester.getRect(bar);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(size.height + 0.5));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
  });

  testWidgets('filter rail compact pieces tab has zero overflow', (tester) async {
    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.dark);
    controller.setTorrentsLayout('rail');
    await _openTorrents(tester, controller, size: const Size(820, 680));
    await _openPiecesTab(tester);
    _expectNoOverflow(tester, 'rail 820x680 pieces');
    expect(find.byKey(const Key('torrent-filter-rail')), findsOneWidget);
    expect(find.byKey(const Key('torrent-piece-map')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('torrent-piece-map-bar'))).height,
      28,
    );
    final rect = tester.getRect(find.byKey(const Key('torrent-piece-map-bar')));
    expect(rect.bottom, lessThanOrEqualTo(680.5));
  });

  testWidgets('capture dark filter rail pieces screenshot', (tester) async {
    await _loadScreenshotFonts();
    final controller = AppController(demo: true);
    await controller.boot();
    controller.setTheme(ThemeMode.dark);
    controller.setTorrentsLayout('rail');
    await _openTorrents(tester, controller, size: const Size(1280, 800));
    await _openPiecesTab(tester);
    await tester.pump(const Duration(milliseconds: 300));
    _expectNoOverflow(tester, 'rail 1280x800 screenshot');
    expect(find.byKey(const Key('torrent-piece-map-bar')), findsOneWidget);

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('piece-map-shot')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      expect(bytes, isNotNull);
      final dir = Directory('/opt/cursor/artifacts');
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      File('/opt/cursor/artifacts/torrents-pieces-bar.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
