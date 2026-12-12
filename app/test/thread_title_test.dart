import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/thread_questions.dart';

void main() {
  test('the title line the board puts first is left out next to the cards', () {
    expect(withoutTitle('Guest forms PR: what next?', 'Guest forms PR: what next?'), '');
    expect(withoutTitle('Guest forms PR: what next?\n\nOne more thing.', 'Guest forms PR: what next?'), 'One more thing.');
    expect(withoutTitle('Something else', 'Guest forms PR: what next?'), 'Something else');
    expect(withoutTitle('Anything', ''), 'Anything');
  });
}
