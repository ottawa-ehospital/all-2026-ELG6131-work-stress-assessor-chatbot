import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/expert.dart';

void main() {
  final bank=parseExpertBank(File('assets/part2.json').readAsStringSync());
  final items=bank.where((q)=>q.domain=='Organization').toList();
  test('Answer order and direction map both endpoints and midpoint',(){
    expect([for(final n in [1,2,3,4,5]) bank.first.stress(n)],[4,3,2,1,0]);
    expect([for(final n in [1,2,3,4,5]) bank.firstWhere((q)=>q.reverse).stress(n)],[0,1,2,3,4]);
  });
  test('Domain is item weighted; results repeat across answer order',(){
    final a={for(final q in items) q.id:q.reverse ? 1 : 5};
    a['HSE-26']=1;
    final result=ExpertResult.calculate(items,a);
    expect(result.score,0.4);
    expect(result.subsets['Change at work'],4/3);
    expect(result.standout,isNull);
    final again=ExpertResult.calculate(items,Map.fromEntries(a.entries.toList().reversed));
    expect(again.subsets,result.subsets);
    expect(again.score,result.score);
  });
  test('Neutral scores tie and select the first subset',(){
    for(final d in domains) {
      final qs=bank.where((q)=>q.domain==d).toList();
      final result=ExpertResult.calculate(qs,{for(final q in qs) q.id:3});
      expect(result.score,2);
      expect(result.standout,qs.first.subset);
    }
  });
  testWidgets('Suggested card is first and highlighted', (tester) async {
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:DomainCards(
      suggested:'Organization',onPick:(_){}))));
    final cards=find.byType(Card);
    expect(cards,findsNWidgets(3));
    expect(find.descendant(of:cards.first,matching:find.text('Organization')),findsOneWidget);
    expect(find.descendant(of:cards.first,matching:find.text('Suggested for you')),findsOneWidget);
    expect(tester.widget<Card>(cards.first).color,isNotNull);
    expect(find.text('Optional'),findsNWidgets(2));
  });
}
