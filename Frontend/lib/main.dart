import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'part1.dart';
import 'expert.dart';
import 'report.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(
    title: 'General Stress Assessor', home: Assessor());
}


const closing = 'This is a short screening based on published questionnaires (Perceived Stress Scale; ILO-WHO Work Stress Scale). It is not a diagnosis. If stress is affecting you, a psychologist, your occupational health service or HR can help. If you ever feel unsafe or in crisis, contact your local emergency number or a crisis line.';

class Assessor extends StatefulWidget {
  const Assessor({super.key});
  @override
  State<Assessor> createState() => _AssessorState();
}

class _AssessorState extends State<Assessor> {
  final bank = rootBundle.loadString('assets/part1.json').then(Assessment.new);
  final answers = <String,int>{};
  final background = <String,String>{};
  int step = 0;

  final completed = <String,ExpertResult>{};
  final completedAnswers = <String,Map<String,int>>{};
  final form = GlobalKey<FormState>();
  bool agreed=false;
  bool expertFirst=false;
  bool exporting=false;
  String readerNote = '';

Future<void> exportReport() async {
  if (exporting) return;
  exporting = true;

  try {
    var draft = readerNote;

    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('In your own words'),
        content: SizedBox(
          width: 460,
          child: TextFormField(
            initialValue: readerNote,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            decoration: const InputDecoration(
              labelText:
                  'Is there anything you would like the reader of your report to know? (optional)',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              floatingLabelAlignment: FloatingLabelAlignment.start,
              border: OutlineInputBorder(),
              helperText: 'Your words appear in the PDF exactly as entered.',
              helperMaxLines: 2,
            ),
            onChanged: (value) => draft = value,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.download),
            label: const Text('Download PDF'),
            onPressed: () => Navigator.pop(dialogContext, draft),
          ),
        ],
      ),
    );

    // Cancel closes the dialog. An empty string still downloads the report.
    if (note == null) return;
    readerNote = note;

    final quick = await bank;
    final experts = parseExpertBank(
      await rootBundle.loadString('assets/part2.json'),
    );

    await downloadReport(
      background,
      quick,
      answers,
      experts,
      completedAnswers,
      closing,
      readerNote: readerNote,
    );
  } catch (error) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not download the report: $error')),
      );
    }
  } finally {
    exporting = false;
  }
}

  void reset() => setState(() {
    readerNote = '';
    completed.clear(); completedAnswers.clear(); background.clear(); answers.clear();
    agreed=false; expertFirst=false; step=0;
  });

  void openExpert({String? domain, Assessment? quick}) {
    final scores = <String,String>{};
    if (quick != null) {
      for (final d in domains) {
        scores[d] = quick.screens.where((q)=>q.domain==d)
          .map((q)=>'${q.area} ${quick.areaScore(q,answers).toStringAsFixed(2)}').join(', ');
      }
    }
    Navigator.push(context,MaterialPageRoute<void>(builder:(_) => ExpertScreen(
      completedAnswers:completedAnswers, exportReport:exportReport,
      initialDomain:domain, quickScores:scores, completed:completed,
      closing:closing.replaceFirst('Perceived Stress Scale; ILO-WHO Work Stress Scale',
        'HSE Management Standards Indicator Tool; Effort–Reward Imbalance questionnaire'),
    )));
  }

  Widget results(Assessment model) {
    final stress = model.stress(answers);
    final work = model.work(answers);
    final concerns = model.concerns(answers);
    final domain = model.suggestion(answers);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Your general stress score is $stress out of 16 (${stress <= 5 ? "lower" : stress <= 10 ? "moderate" : "higher"}). Your overall work stress level is ${work >= 2.5 ? "high" : work >= 1.5 ? "moderate" : "low"}.'),
      if (concerns.isEmpty) const Text('No work area reached the possible concern threshold.'),
      for (final (i,q) in concerns.take(2).indexed)
        Text('${i == 0 ? "The work area that stood out most is" : "The second area is"} ${q.area} (${model.areaLabel(model.areaScore(q,answers))}).'),
      const Text("Each bar shows how much stress you reported in that area, from 0 (none) to 4 (a lot). Up to two areas answered Often or Always receive extra questions. Areas marked 'followed up' show the average of all their answered questions."),
      for (final d in domains) ...[
        Padding(padding:const EdgeInsets.only(top:16),child:Text(d,style:Theme.of(context).textTheme.titleMedium)),
        for(final q in model.screens.where((q)=>q.domain==d))
          ScoreBar(q.area,model.areaScore(q,answers),followed:model.bank.any(
            (item)=>item.area==q.area && item.role=='follow-up' && answers.containsKey(item.id))),
      ],
      const Text('You can take any of these. The suggested one matches the area that stood out most in your answers.'),
      DomainCards(suggested:domain,onPick:(d)=>openExpert(domain:d,quick:model)),
      FilledButton.icon(onPressed:exportReport,icon:const Icon(Icons.download),label:const Text('Download my report (PDF)')),
      const Text(closing),
      TextButton(onPressed:reset,child:const Text('Finish and clear session')),
    ]);
  }

  Widget content(Assessment model) {
    if(step==0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Your name and answers are used to create your personal report. They are not shared with anyone unless you choose to download and send the report yourself. This is a demo tool: please do not use it for real clinical decisions.'),
      CheckboxListTile(title:const Text('I agree'),value:agreed,
        onChanged:(value)=>setState(()=>agreed=value??false)),
      FilledButton(onPressed:agreed ? ()=>setState((){expertFirst=false;step=1;}) : null,
        child:const Text('Start the quick check')),
      OutlinedButton(onPressed:agreed ? ()=>setState((){expertFirst=true;step=1;}) : null,
        child:const Text('Start an expert questionnaire')),
    ]);
    if(step==1) return Form(key:form,child:Column(children:[
      for(final label in ['Full name','Job title','Department'])
        TextFormField(initialValue:background[label],maxLength:120,
          decoration:InputDecoration(labelText:label=='Full name' ? 'Full name (required)' : '$label (optional)'),
          validator:(value)=>label=='Full name' && (value??'').trim().isEmpty ? 'Enter your full name for the report.' : null,
          onChanged:(value)=>background[label]=value.trim()),
      DropdownButtonFormField<String>(
        decoration:const InputDecoration(labelText:'Shift pattern (optional)'),
        initialValue:background['Shift pattern']??'',
        items:[for(final shift in ['','Day','Night','Rotating','Other'])
          DropdownMenuItem(value:shift,child:Text(shift.isEmpty?'Not provided':shift))],
        onChanged:(value)=>background['Shift pattern']=value??''),
      FilledButton(onPressed:(){
        if(!form.currentState!.validate()) return;
        if(expertFirst) {setState(()=>step=3);openExpert();}
        else {setState(()=>step=2);}
      },child:const Text('Continue')),
    ]));
    if(step==3) return Column(children:[
      FilledButton(onPressed:()=>openExpert(),child:const Text('Expert questionnaires')),
      OutlinedButton(onPressed:()=>setState(()=>step=2),child:const Text('Take the quick check')),
      TextButton(onPressed:reset,child:const Text('Finish and clear session')),
    ]);
    final sequence = model.sequence(answers);
    if (answers.length == sequence.length) return results(model);
    final q = sequence[answers.length];
    final options = q.format == 'pss' ? ['Never','Almost never','Sometimes','Fairly often','Very often']
        : ['Never','Rarely','Sometimes','Often','Always'];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      LinearProgressIndicator(value:answers.length/(answers.length < 11 ? 15 : sequence.length)),
      Text('Question ${answers.length+1} · ${answers.length < 11 ? "11–15 in total" : "${sequence.length} in total"}'),
      const SizedBox(height:24),
      if (q.format == 'work') const Text('How often is this true for you at work?'),
      Text(q.wording,style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:16),
      for (final (i,label) in options.indexed)
        OutlinedButton(onPressed:() => setState(() => answers[q.id]=i),child:Text('$label ($i)')),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(appBar:AppBar(title:const Text('General Stress Assessor')),
    body:ListView(padding:const EdgeInsets.all(24),children:[Center(child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:640),child:FutureBuilder<Assessment>(
        future:bank,builder:(_,snapshot) {
          if (snapshot.hasError) return const Text('Could not load the question bank.');
          if (!snapshot.hasData) return const LinearProgressIndicator();
          return content(snapshot.requireData);
        })))]));
}
