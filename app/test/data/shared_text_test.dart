// What becomes of text that another app shares.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevintasks/data/shared_text.dart';

void main() {
  List<String> addressesOf(TaskDraft draft) => [for (final link in draft.links) link.url];

  test('the first line becomes the title, and the rest the details', () {
    final draft = readSharedText('\n Buy paint \nTwo litres\n\nWhite\n');
    expect(draft.title, 'Buy paint');
    expect(draft.notes, 'Two litres\n\nWhite');
    expect(draft.links, isEmpty);
  });

  test('an address becomes a link, without the sentence around it', () {
    final draft = readSharedText(
      'Read this\nSee (https://example.com/a?b=1), or http://b.example.',
    );
    expect(addressesOf(draft), ['https://example.com/a?b=1', 'http://b.example']);
    expect(draft.notes, 'See (https://example.com/a?b=1), or http://b.example.');
  });

  test('a page from a browser has its name and its address', () {
    final draft = readSharedText('https://example.com/soup', subject: 'Onion soup');
    expect(draft.title, 'Onion soup');
    expect(draft.notes, '');
    expect(addressesOf(draft), ['https://example.com/soup']);
  });

  test('an address alone is title and link', () {
    final draft = readSharedText('https://example.com/soup');
    expect(draft.title, 'https://example.com/soup');
    expect(addressesOf(draft), ['https://example.com/soup']);
  });

  test('a name that comes twice is there once', () {
    final draft = readSharedText('Onion soup\nFor four', subject: 'Onion soup');
    expect(draft.title, 'Onion soup');
    expect(draft.notes, 'For four');
  });

  test('what home would not take is cut or left out', () {
    final manyLinks = [for (var number = 0; number < 30; number++) 'https://example.com/$number'];
    final draft = readSharedText('${'🌱' * 2000}\n${'a' * 9000}\n${manyLinks.join(' ')}');
    expect(draft.title, '🌱' * 1024);
    expect(draft.notes, 'a' * 8192);
    expect(draft.links, hasLength(20));
    expect(readSharedText('ftp://example.com http://[broken').links, isEmpty);
  });

  test('nothing gives an empty start', () {
    expect(readSharedText('  \n').title, '');
  });
}
