import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:niraah/features/doctor/domain/doctor_work.dart';
import 'package:niraah/features/doctor/presentation/wellness_advice_pages.dart';
import 'package:niraah/features/provider_work/domain/provider_work.dart';

import '../helpers/pump_app.dart';

// Spec 011 §7 in the app: start -> add a catalogue line -> confirm wording -> sign with a fresh second factor ->
// read-only view with document and correction. The server enforces every rule; these check the screens send what
// she chose and reach every step.

Json advice({String status = 'draft', List<Json> lines = const <Json>[], List<Json> wording = const <Json>[]}) => <String, dynamic>{
  'id': status == 'draft' ? 'rx1' : 'rx1',
  'status': status,
  'memberId': 'm1',
  'memberName': 'Asha Verma',
  'appointmentId': 'a1',
  'replaces': null,
  'assessment': 'Tired most days.',
  'advice': 'Take metformin as your doctor said.',
  'seeDoctorLine': null,
  'followUpOn': null,
  'testsAdvised': <String>[],
  'lines': lines,
  'wording': wording,
  'signedAt': status == 'draft' ? null : '2026-12-01T10:00:00Z',
  'verificationCode': status == 'draft' ? null : 'NRH-1234',
};

const Json d3Line = <String, dynamic>{
  'supplementId': 's-d3',
  'supplement': 'Vitamin D3',
  'form': 'Tablet',
  'strength': '1000 IU',
  'dosePattern': '1-0-0',
  'timing': 'after_food',
  'duration': '8 weeks',
  'instructions': null,
};

class FakeAdvice implements DoctorWorkRepository {
  FakeAdvice(this.current);

  Json current;
  final List<String> calls = <String>[];
  Json? lastPatch;
  String? signedWith;

  @override
  Future<String> createPrescription(String appointmentId) async {
    calls.add('create:$appointmentId');
    return 'rx1';
  }

  @override
  Future<String> createPrescriptionFor(String memberId) async {
    calls.add('createFor:$memberId');
    return 'rx1';
  }

  @override
  Future<Json> prescription(String id) async => current;

  @override
  Future<Json> medicines(String memberId) async => <String, dynamic>{'shared': true, 'recorded': false, 'onMedication': false};

  @override
  Future<List<Json>> supplements() async => <Json>[
    <String, dynamic>{'id': 's-d3', 'name': 'Vitamin D3', 'form': 'Tablet', 'strength': '1000 IU', 'description': 'Everyday vitamin D.', 'packSize': '60 tablets', 'pricePaise': 24900},
  ];

  @override
  Future<Json> updatePrescription(String id, Json patch) async {
    calls.add('update');
    lastPatch = patch;
    final List<Json> lines = <Json>[
      for (final dynamic l in patch['lines'] as List<dynamic>) <String, dynamic>{...d3Line, ...(l as Json)},
    ];
    current = <String, dynamic>{...current, 'lines': lines};
    return current;
  }

  @override
  Future<Json> confirmWording(String id, String field) async {
    calls.add('confirm:$field');
    current = <String, dynamic>{
      ...current,
      'wording': <Json>[
        <String, dynamic>{'field': field, 'label': 'Advice', 'confirmed': true},
      ],
    };
    return current;
  }

  @override
  Future<Json> signPrescription(String id, String proofId) async {
    calls.add('sign');
    signedWith = proofId;
    current = <String, dynamic>{...current, 'status': 'signed', 'signedAt': '2026-12-01T10:00:00Z', 'verificationCode': 'NRH-1234'};
    return current;
  }

  @override
  Future<String> correctPrescription(String id) async {
    calls.add('correct:$id');
    current = <String, dynamic>{...current, 'id': 'rx2', 'status': 'draft', 'replaces': id};
    return 'rx2';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeWork implements ProviderWorkRepository {
  final List<String> asked = <String>[];

  @override
  Future<String> freshStaff(String password, String code) async {
    asked.add('$password/$code');
    return 'proof-1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A tall phone, so every panel of the editor is built (the lists are lazy).
void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A text field by its label.
Finder field(String label) => find.byWidgetPredicate((Widget w) => w is TextField && w.decoration?.labelText == label);

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pump();
  await tester.tap(find.text(text).last);
  await settle(tester);
}

void main() {
  testWidgets('spec 011 §7 AC21, AC43, AC22: add a catalogue line, confirm the wording, sign with a fresh second factor', (WidgetTester tester) async {
    tall(tester);
    final FakeAdvice repo = FakeAdvice(
      advice(
        wording: <Json>[
          <String, dynamic>{'field': 'advice', 'label': 'Advice', 'confirmed': false},
        ],
      ),
    );
    final FakeWork work = FakeWork();
    await tester.pumpApp(AdviceEditorPage(adviceId: 'rx1', repository: repo, providerWork: work));
    await settle(tester);
    expect(find.text('Wellness advice'), findsWidgets);

    // A line is chosen from the catalogue only.
    await tapText(tester, 'Add a supplement');
    expect(find.text('Choose from the catalogue'), findsOneWidget);
    // Spec 011 §7 3a: each entry shows its description and pack · rate.
    expect(find.text('Everyday vitamin D.'), findsOneWidget);
    expect(find.text('60 tablets · ₹249'), findsOneWidget);
    await tapText(tester, 'Vitamin D3 · Tablet · 1000 IU');
    await tester.enterText(field('Dose pattern'), '1-0-0');
    await tapText(tester, 'Save');
    expect(find.text('Vitamin D3 · Tablet · 1000 IU'), findsOneWidget);

    // Wording that names a medicine is confirmed per field.
    await tapText(tester, 'It refers to a medicine from her own doctor');
    expect(repo.calls, contains('confirm:advice'));

    // Signing saves first, then asks for her password and code again.
    await tapText(tester, 'Sign and send');
    expect(repo.lastPatch!['lines'], <Object>[
      <String, dynamic>{'supplementId': 's-d3', 'dosePattern': '1-0-0', 'timing': null, 'duration': null, 'instructions': null},
    ]);
    expect(find.text("Check it's you"), findsOneWidget);
    await tester.enterText(field('Password'), 'secret');
    await tester.enterText(field('Authenticator code'), '123456');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await settle(tester);
    expect(work.asked, <String>['secret/123456']);
    expect(repo.signedWith, 'proof-1');
    expect(repo.calls.last, 'sign');

    // Signed: read only, with the document and a correction.
    expect(find.text('Sign and send'), findsNothing);
    expect(find.text('Open the document'), findsOneWidget);
    expect(find.text('Write a correction'), findsOneWidget);
    expect(find.textContaining(RegExp('NRH-1234')), findsOneWidget);
  });

  testWidgets('spec 011 AC23: a correction starts a new draft from signed advice', (WidgetTester tester) async {
    tall(tester);
    final FakeAdvice repo = FakeAdvice(advice(status: 'signed', lines: <Json>[d3Line]));
    await tester.pumpApp(AdviceEditorPage(adviceId: 'rx1', repository: repo, providerWork: FakeWork()));
    await settle(tester);
    await tapText(tester, 'Write a correction');
    expect(repo.calls, <String>['correct:rx1']);
    expect(find.text('Sign and send'), findsOneWidget);
  });

  testWidgets('a replaced one offers no correction', (WidgetTester tester) async {
    tall(tester);
    final FakeAdvice repo = FakeAdvice(advice(status: 'replaced', lines: <Json>[d3Line]));
    await tester.pumpApp(AdviceEditorPage(adviceId: 'rx1', repository: repo, providerWork: FakeWork()));
    await settle(tester);
    expect(find.text('Open the document'), findsOneWidget);
    expect(find.text('Write a correction'), findsNothing);
  });

  testWidgets('spec 011 §7 "Who and when" 2: from her patient profile she starts advice for the member and lands in the editor', (WidgetTester tester) async {
    tall(tester);
    final FakeAdvice repo = FakeAdvice(advice());
    await tester.pumpApp(
      Builder(
        builder: (BuildContext c) => TextButton(
          onPressed: () => startAdviceFor(c, 'm1', repository: repo),
          child: const Text('go'),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await settle(tester);
    expect(repo.calls, <String>['createFor:m1']);
    expect(find.text('Sign and send'), findsOneWidget);
  });
}
