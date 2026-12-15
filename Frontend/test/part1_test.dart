import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/part1.dart';

void main() {
  final model = Assessment(File('assets/part1.json').readAsStringSync());
  Map<String,int> base(int n) => {for(final q in model.sequence({})) q.id:n};
  test('Positive PSS items are reversed', () {
    expect(model.stress({...base(0),'PSS-4':4,'PSS-5':4}),0);
    expect(model.stress({...base(0),'PSS-2':4,'PSS-10':4}),16);
  });
  test('Screeners at two do not branch but may suggest a domain', () {
    expect(model.sequence(base(2)).length,11);
    expect(model.suggestion(base(2)),'Organization');
    expect(model.suggestion(base(1)),isNull);
  });
  test('The highest two flags win, with bank order breaking ties', () {
    final a = {...base(0),'DIR-S':3,'OWN-S':3,'TEC-S':4};
    expect(model.sequence(a).skip(11).map((q)=>q.id),['TEC-1','DIR-1','DIR-2']);
  });
  test('Maximum length and repeatability', () {
    final a = base(4);
    final path = model.sequence(a);
    expect(path.length,15);
    for(final q in path.skip(11)) { a[q.id]=0; }
    final copy = Map<String,int>.fromEntries(a.entries.toList().reversed);
    expect(model.sequence(copy),path);
    expect(model.stress(copy),model.stress(a));
    expect(model.work(copy),model.work(a));
    expect(model.concerns(copy),model.concerns(a));
    expect(model.suggestion(a),'Organization'); // OWN is first remaining 4.
  });
  test('Follow-ups can change the suggested domain', () {
    final a = {...base(0),'SUP-S':4,'SUP-1':0,'SUP-2':0,'TEC-S':3,'TEC-1':3};
    expect(model.suggestion(a),'Work tasks');
  });
}
