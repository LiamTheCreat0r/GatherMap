import 'package:flutter_test/flutter_test.dart';
import 'package:gathermap/features/chats/domain/gif.dart';
import 'package:gathermap/features/chats/domain/poll.dart';

Poll _poll({bool multiple = false, Map<String, Set<String>>? votes}) => Poll(
  id: 'p',
  messageId: 'm',
  chatId: 'c',
  authorId: 'lea',
  question: 'Où ?',
  allowsMultiple: multiple,
  options: const [
    PollOption(id: 'a', label: 'Plage'),
    PollOption(id: 'b', label: 'Parc'),
    PollOption(id: 'c', label: 'Bar'),
  ],
  votes: votes ?? {'a': {}, 'b': {}, 'c': {}},
);

void main() {
  group('toggled', () {
    test('a single-choice poll moves the answer', () {
      final poll = _poll(
        votes: {
          'a': {'me'},
        },
      );
      expect(poll.toggled('me', 'b'), {'b'});
    });

    test('tapping the picked option withdraws it', () {
      final poll = _poll(
        votes: {
          'a': {'me'},
        },
      );
      expect(poll.toggled('me', 'a'), isEmpty);
    });

    test('a multiple-choice poll adds and removes', () {
      final poll = _poll(
        multiple: true,
        votes: {
          'a': {'me'},
        },
      );
      expect(poll.toggled('me', 'b'), {'a', 'b'});
      expect(poll.toggled('me', 'a'), isEmpty);
    });
  });

  test('withChoices replaces only that person\'s answer', () {
    final poll = _poll(
      votes: {
        'a': {'me', 'lea'},
        'b': {},
        'c': {},
      },
    ).withChoices('me', {'c'});
    expect(poll.votes['a'], {'lea'});
    expect(poll.votes['c'], {'me'});
    expect(poll.voterCount, 2);
  });

  test('voterCount counts people, not ticks', () {
    final poll = _poll(
      multiple: true,
      votes: {
        'a': {'me', 'lea'},
        'b': {'me'},
        'c': {},
      },
    );
    expect(poll.voterCount, 2);
  });

  group('PollRules', () {
    String? problem(String question, List<String> options) =>
        PollDraft(question: question, options: options).problem;

    test('a question and two answers are enough', () {
      expect(problem('Où ?', ['Ici', 'Là', '  ']), isNull);
    });

    test('refuses a blank question, one answer, or duplicates', () {
      expect(problem('  ', ['a', 'b']), isNotNull);
      expect(problem('Où ?', ['a', ' ']), isNotNull);
      expect(problem('Où ?', ['Ici', 'ici ']), isNotNull);
    });

    test('refuses more than ten answers or overlong text', () {
      expect(problem('Où ?', [for (var i = 0; i < 11; i++) '$i']), isNotNull);
      expect(problem('x' * 201, ['a', 'b']), isNotNull);
      expect(problem('Où ?', ['a', 'b' * 81]), isNotNull);
    });
  });

  test('GifRules only lets KLIPY addresses be sent', () {
    expect(
      GifRules.isAllowedUrl('https://static.klipy.com/ii/x/sm.gif'),
      isTrue,
    );
    expect(GifRules.isAllowedUrl('http://static.klipy.com/x.gif'), isFalse);
    expect(
      GifRules.isAllowedUrl('https://static.klipy.com.evil.io/x.gif'),
      isFalse,
    );
    expect(
      GifRules.isAllowedUrl('https://media3.giphy.com/media/x/200w.gif'),
      isFalse,
      reason: 'GIPHY is no longer the provider',
    );
  });

  test('GifRules still shows GIPHY GIFs sent before KLIPY', () {
    expect(
      GifRules.isDisplayableUrl('https://static.klipy.com/ii/x/sm.gif'),
      isTrue,
    );
    expect(
      GifRules.isDisplayableUrl('https://media3.giphy.com/media/x/200w.gif'),
      isTrue,
    );
    expect(GifRules.isDisplayableUrl('https://i.giphy.com/x.gif'), isTrue);
    expect(GifRules.isDisplayableUrl('http://media.giphy.com/x.gif'), isFalse);
    expect(
      GifRules.isDisplayableUrl('https://media.giphy.com.evil.io/x.gif'),
      isFalse,
    );
  });
}
