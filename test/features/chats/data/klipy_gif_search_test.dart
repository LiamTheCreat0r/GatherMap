import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/chats/data/klipy_gif_search.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _rendition(String host, String id, String size) => {
  'gif': {
    'url': 'https://$host/gifs/$id/$size.gif',
    'width': size == 'sm' ? 200 : 90,
    'height': size == 'sm' ? 150 : 68,
    'size': 1000,
  },
};

Map<String, dynamic> _item(
  String id, {
  String host = 'static.klipy.com',
  String type = 'gif',
}) => {
  'id': id,
  'slug': 'slug-$id',
  'title': 'GIF $id',
  'type': type,
  'file': {
    'md': _rendition(host, id, 'md'),
    'sm': _rendition(host, id, 'sm'),
    'xs': _rendition(host, id, 'xs'),
  },
};

String _page(List<Map<String, dynamic>> items) => jsonEncode({
  'result': true,
  'data': {'data': items, 'current_page': 1, 'per_page': 24},
});

void main() {
  test('search asks KLIPY in French and parses the renditions', () async {
    late Uri asked;
    final search = KlipyGifSearch(
      apiKey: 'key',
      client: MockClient((request) async {
        asked = request.url;
        return http.Response(
          _page([
            _item('a'),
            _item('b', host: 'evil.example'),
            _item('c', type: 'ad'),
          ]),
          200,
        );
      }),
    );

    final gifs = await search.search('  apéro ');

    expect(asked.host, 'api.klipy.com');
    expect(asked.path, '/api/v1/key/gifs/search');
    expect(asked.queryParameters['q'], 'apéro');
    expect(asked.queryParameters['locale'], 'fr');
    expect(asked.queryParameters['per_page'], '24');
    expect(asked.queryParameters.containsKey('customer_id'), isFalse);
    expect(
      gifs,
      hasLength(1),
      reason: 'a non-KLIPY address and an ad are dropped',
    );
    expect(gifs.single.url, 'https://static.klipy.com/gifs/a/sm.gif');
    expect(gifs.single.previewUrl, 'https://static.klipy.com/gifs/a/xs.gif');
    expect(gifs.single.title, 'GIF a');
    expect(gifs.single.aspectRatio, closeTo(200 / 150, 0.001));
  });

  test('a blank search sends nothing', () async {
    var calls = 0;
    final search = KlipyGifSearch(
      apiKey: 'key',
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    expect(await search.search('   '), isEmpty);
    expect(calls, 0);
  });

  test(
    'trending hits the trending endpoint within KLIPY page bounds',
    () async {
      late Uri asked;
      final search = KlipyGifSearch(
        apiKey: 'key',
        client: MockClient((request) async {
          asked = request.url;
          return http.Response(_page([_item('t')]), 200);
        }),
      );

      final gifs = await search.trending(limit: 100);

      expect(asked.path, '/api/v1/key/gifs/trending');
      expect(asked.queryParameters['per_page'], '50');
      expect(gifs.single.id, 't');
    },
  );

  test('an HTTP failure or a refused result throws', () async {
    final failing = KlipyGifSearch(
      apiKey: 'key',
      client: MockClient(
        (_) async => http.Response('{"message":"Unauthorized"}', 401),
      ),
    );
    expect(failing.trending(), throwsA(isA<GifSearchException>()));

    final refused = KlipyGifSearch(
      apiKey: 'key',
      client: MockClient(
        (_) async => http.Response('{"result":false,"errors":{}}', 200),
      ),
    );
    expect(refused.search('chat'), throwsA(isA<GifSearchException>()));
  });
}
