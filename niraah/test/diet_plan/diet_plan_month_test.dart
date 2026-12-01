import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:niraah/features/diet_plan/domain/diet_plan.dart';
import 'package:niraah/features/diet_plan/presentation/diet_plan_page.dart';

import '../helpers/pump_app.dart';

// Spec 010 §6a.2 (project owner, 2026-12-01): a 30-day plan. The first week arrives at once, the page
// shows "Making the rest of your month" and refreshes quietly until all 30 days are there.

const DietNutrients _n = DietNutrients(energyKcal: 400, proteinG: 12, carbohydrateG: 50, fatG: 10, fibreG: 5);

DietDay _day(int n, DateTime start) => DietDay(
  day: n,
  date: start.add(Duration(days: n - 1)),
  meals: <DietMeal>[
    for (final String slot in <String>['breakfast', 'mid_morning', 'lunch', 'evening_snack', 'dinner'])
      DietMeal(
        slot: slot,
        reason: 'Steady energy',
        items: <DietItem>[DietItem(id: 'i$n$slot', food: DietOption('f$n', 'Dish of day $n'), count: 1, unit: 'katori', nutrients: _n, swaps: const <DietOption>[])],
        totals: _n,
      ),
  ],
  totals: _n,
);

DietReady _plan(int ready, DateTime start) => DietReady(
  madeByModel: true,
  cautions: const <String>['Made by AI'],
  shortCaution: 'AI-made · not reviewed · check allergens',
  starterDataNote: null,
  caloriesHidden: false,
  canMakeNewWeek: false,
  days: <DietDay>[for (int i = 1; i <= ready; i++) _day(i, start)],
  lengthDays: 30,
  stillMaking: ready < 30,
);

class _MonthRepo implements DietPlanRepository {
  _MonthRepo(this.start);
  final DateTime start;
  int opens = 0;

  @override
  Future<DietPlanState> open() async => _plan(opens++ == 0 ? 7 : 30, start);
  @override
  Future<DietPlanState> newWeek() async => _plan(7, start);
  @override
  Future<DietPlanState> swap(String itemId, String? foodId) async => _plan(30, start);
  @override
  Future<FoodProfile?> profile() async => null;
  @override
  Future<FoodProfile> saveProfile(FoodProfile p) async => p;
  @override
  Future<List<DietOption>> foods() async => const <DietOption>[];
}

void main() {
  test('the 30-day fields are read, and an older server (a week, no fields) still works', () {
    final Map<String, dynamic> base = <String, dynamic>{
      'status': 'ready',
      'madeBy': 'rules',
      'cautions': <String>[],
      'shortCaution': '',
      'starterDataNote': null,
      'caloriesHidden': false,
      'canMakeNewWeek': true,
      'days': <dynamic>[],
    };
    final DietReady month = DietPlanState.fromJson(<String, dynamic>{...base, 'lengthDays': 30, 'stillMaking': true}) as DietReady;
    expect(month.lengthDays, 30);
    expect(month.stillMaking, isTrue);
    final DietReady old = DietPlanState.fromJson(base) as DietReady;
    expect(old.stillMaking, isFalse);
  });

  testWidgets('first week now, rest follows: progress card, quiet refresh to 30 days, week jumps', (WidgetTester t) async {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final _MonthRepo repo = _MonthRepo(today);
    await t.pumpWidget(wrapApp(DietPlanPage(repository: repo)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));

    expect(find.text('Your 30-day plan'), findsOneWidget);
    expect(find.text('Day 1 of 30'), findsOneWidget);
    expect(find.byKey(const Key('diet-making-rest')), findsOneWidget);
    expect(find.textContaining('7 of 30 days ready'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget); // today's chip is marked
    expect(find.byKey(const Key('diet-week-2')), findsNothing); // week 2 not made yet

    // The page asks again after 12 s and gets the whole month.
    await t.pump(const Duration(seconds: 13));
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(repo.opens, 2);
    expect(find.byKey(const Key('diet-making-rest')), findsNothing);
    expect(find.text('Day 1 of 30'), findsOneWidget); // she stays on the day she was on

    // Week 5 jumps to day 29.
    final Finder week5 = find.byKey(const Key('diet-week-5'));
    await t.ensureVisible(week5);
    await t.pump();
    await t.tap(week5);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Day 29 of 30', skipOffstage: false), findsOneWidget); // the header has scrolled up
    expect(find.textContaining('Dish of day 29', findRichText: true, skipOffstage: false), findsWidgets);

    // No more refreshes once every day is made.
    await t.pump(const Duration(seconds: 30));
    expect(repo.opens, 2);
  });
}
