import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/chats/data/giphy_gif_search.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _item(String id, {String host = 'media1.giphy.com'}) => {
  'id': id,
  'title': 'GIF $id',
  'images': {
    'fixed_width': {
      'url': 'https://$host/media/$id/200w.gif',
      'width': '200',
      'height': '150',
    },
    'fixed_width_downsampled': {'url': 'https://$host/media/$id/200w_d.gif'},
  },
};

void main() {
  test('search asks GIPHY in French and parses the renditions', () async {
    late Uri asked;
    final search = GiphyGifSearch(
      apiKey: 'key',
      client: MockClient((request) async {
        asked = request.url;
        return http.Response(
          jsonEncode({
            'data': [_item('a'), _item('b', host: 'evil.example')],
          }),
          200,
        );
      }),
    );

    final gifs = await search.search('  apéro ');

    expect(asked.path, '/v1/gifs/search');
    expect(asked.queryParameters['q'], 'apéro');
    expect(asked.queryParameters['lang'], 'fr');
    expect(asked.queryParameters['api_key'], 'key');
    expect(gifs, hasLength(1), reason: 'a non-GIPHY address is dropped');
    expect(gifs.single.url, 'https://media1.giphy.com/media/a/200w.gif');
    expect(
      gifs.single.previewUrl,
      'https://media1.giphy.com/media/a/200w_d.gif',
    );
    expect(gifs.single.aspectRatio, closeTo(200 / 150, 0.001));
  });

  test('a blank search sends nothing', () async {
    var calls = 0;
    final search = GiphyGifSearch(
      apiKey: 'key',
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    expect(await search.search('   '), isEmpty);
    expect(calls, 0);
  });

  test('trending hits the trending endpoint; a failure throws', () async {
    final search = GiphyGifSearch(
      apiKey: 'key',
      client: MockClient(
        (request) async => request.url.path.endsWith('/trending')
            ? http.Response('{"message":"Unauthorized"}', 401)
            : http.Response('{}', 200),
      ),
    );
    expect(search.trending(), throwsA(isA<GifSearchException>()));
  });
}
