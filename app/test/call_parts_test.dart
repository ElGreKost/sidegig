import 'package:flutter_test/flutter_test.dart';
import 'package:sidegig_app/call/md_parts.dart';

void main() {
  group('markdown blocks', () {
    test('headings, paragraphs, lists, a table and code, in order', () {
      final b = mdBlocks('''
## Open PRs
Two wait for review,
both small.

- app 1029: **Your turn** bar
- ai 1349: traces
  hide secrets

1. Merge 1029
2) Deploy

| PR | State |
|---|---|
| 1029 | review |

```
hive staging down
```
> a quote''');
      expect(b.map((x) => x.kind), [
        MdBlockKind.heading,
        MdBlockKind.paragraph,
        MdBlockKind.bullets,
        MdBlockKind.numbered,
        MdBlockKind.table,
        MdBlockKind.code,
        MdBlockKind.paragraph,
      ]);
      expect(b[0].text, 'Open PRs');
      expect(b[1].text, 'Two wait for review, both small.');
      expect(b[2].items, ['app 1029: **Your turn** bar', 'ai 1349: traces hide secrets']);
      expect(b[3].items, ['Merge 1029', 'Deploy']);
      expect(b[4].table!.rows, [
        ['1029', 'review'],
      ]);
      expect(b[5].text, 'hive staging down');
      expect(b[6].text, 'a quote');
    });

    test('plain text is one paragraph; empty text is nothing', () {
      expect(mdBlocks('Just a sentence.').single.text, 'Just a sentence.');
      expect(mdBlocks('  \n\n'), isEmpty);
    });

    test('inline marks become spans', () {
      final s = mdSpans('Run `hive sync`, then **merge** [the PR](https://x.y/1).');
      expect(s.map((x) => x.text).join(), 'Run hive sync, then merge the PR.');
      expect(s.where((x) => x.code).single.text, 'hive sync');
      expect(s.where((x) => x.bold).single.text, 'merge');
    });
  });

  group('parts from the tool', () {
    test('a list of title and markdown', () {
      final p = partsFrom({
        'parts': [
          {'title': 'Open PRs', 'markdown': '- 1029'},
          {'title': '', 'markdown': ''},
          {'title': 'Next', 'markdown': 'Merge it.'},
        ],
      });
      expect(p.map((x) => x.title), ['Open PRs', 'Next']);
      expect(p.first.blocks.single.kind, MdBlockKind.bullets);
      expect(p.last.toMarkdown(), '**Next**\nMerge it.');
    });

    test('the same list as a JSON string, a single part, or a bare markdown', () {
      expect(partsFrom({'parts': '[{"title":"A","markdown":"x"}]'}).single.title, 'A');
      expect(partsFrom({'parts': {'title': 'B', 'markdown': 'y'}}).single.title, 'B');
      expect(partsFrom({'title': 'C', 'markdown': 'z'}).single.title, 'C');
      expect(partsFrom({'parts': 'not json'}).single.blocks.single.text, 'not json');
      expect(partsFrom({}), isEmpty);
    });

    test('a part is said by its say, else by its words without marks', () {
      final p = partsFrom({
        'parts': [
          {'title': 'T', 'markdown': '| A | B |\n|---|---|\n| 1 | 2 |', 'say': 'One row: A is 1.'},
          {'title': 'U', 'markdown': '- **Merge** it\n- run `hive sync`'},
        ],
      });
      expect(p[0].say, 'One row: A is 1.');
      expect(p[0].spokenWords, 5);
      expect(p[1].spokenWords, 5);
    });

    test('at most $maxParts parts', () {
      final many = [for (var i = 0; i < 20; i++) {'title': 'P$i', 'markdown': 'x'}];
      expect(partsFrom({'parts': many}).length, maxParts);
    });
  });
}
