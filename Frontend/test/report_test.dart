import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/main.dart';
import 'package:flutter_frontend/expert.dart';
import 'package:flutter_frontend/part1.dart';
import 'package:flutter_frontend/report.dart';

void main() {
  test('Combined guest report includes full appendix and scores',(){
    final quick=Assessment(File('assets/part1.json').readAsStringSync());
    final experts=parseExpertBank(File('assets/part2.json').readAsStringSync());
    final quickAnswers={for(final q in quick.sequence({})) q.id:2};
    final expertAnswers={for(final q in experts.where((q)=>q.domain=='Organization')) q.id:3};
    final data=reportContents({'Full name':'Iman Test'},quick,quickAnswers,
      experts,{'Organization':expertAnswers},closing);
    final text=jsonEncode(data['blocks']);
    expect(text,contains('8 out of 16 (moderate)'));
    expect(text,contains('Domain score: 2.00 out of 4 (possible concern)'));
    expect(text,contains('Suggested expert domain: Organization'));
    expect(RegExp('Answer: ').allMatches(text).length,21);
    for(final id in [...quickAnswers.keys,...expertAnswers.keys]) {
      expect(text,contains('$id.'));
    }
    for(final title in ['Personal details','Part 1','Part 2','Appendix','Scoring notes','Screening information']) {
      expect(text,contains(title));
    }
  });
  testWidgets('Guest needs consent and name for direct expert entry',(tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    final expert=find.widgetWithText(OutlinedButton,'Start an expert questionnaire');
    expect(tester.widget<OutlinedButton>(expert).onPressed,isNull);
    await tester.tap(find.text('I agree')); await tester.pump();
    await tester.tap(expert); await tester.pumpAndSettle();
    await tester.tap(find.text('Continue')); await tester.pump();
    expect(find.text('Enter your full name for the report.'),findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first,'Iman Test');
    await tester.tap(find.text('Continue')); await tester.pumpAndSettle();
    expect(find.text('Organization'),findsOneWidget);
  });
}
