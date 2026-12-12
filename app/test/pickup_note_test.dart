import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/models.dart';
import 'package:sidegig_app/screens/thread.dart';

ThreadMessage m(String kind, String text) =>
    ThreadMessage(kind: kind, author: 'kostis', agentId: 'kostis', when: '2026-12-12 16:10', text: text);

void main() {
  test("the board's pick-up note is recognised, other lines are not", () {
    expect(isPickupNote(m('status', 'Picked up. Working on it; a heartbeat line follows every 2 minutes.')), isTrue);
    expect(isPickupNote(m('status', 'Closed.')), isFalse);
    expect(isPickupNote(m('message', 'Picked up. Thanks')), isFalse);
  });

  test('the first message drops the title the header already shows', () {
    expect(firstWithoutTitle(m('message', 'Hi from Giannis\n\nHi Kostis! Giannis says hi.'), 'Hi from Giannis').text,
        'Hi Kostis! Giannis says hi.');
    expect(firstWithoutTitle(m('message', "Hi from Giannis's team: hello"), 'Hi from Giannis').text,
        "Hi from Giannis's team: hello");
    expect(firstWithoutTitle(m('message', 'Hi from Giannis'), 'Hi from Giannis').text, 'Hi from Giannis');
    expect(firstWithoutTitle(m('message', 'Other text'), 'Hi from Giannis').text, 'Other text');
  });
}
