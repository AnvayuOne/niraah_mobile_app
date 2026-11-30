import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:niraah/features/meals/data/api_meals_repository.dart';
import 'package:niraah/features/meals/data/meal_notifier.dart';
import 'package:niraah/features/meals/domain/meals.dart';
import 'package:niraah/features/meals/presentation/manual_meal_page.dart';
import 'package:niraah/features/meals/presentation/my_day_card.dart';
import 'package:niraah/features/meals/presentation/today_plan_page.dart';

import '../helpers/fake_api.dart';
import '../helpers/pump_app.dart';

// Logging by hand, "I ate something else", My day and the phone-scheduled notes (spec 010 §6 rule 3, §6b, §6c).

const Nutrients _per100 = Nutrients(energyKcal: 100, proteinG: 4, carbohydrateG: 20, fatG: 2, fibreG: 3);
const FoodOption _poha = FoodOption(id: 'f-poha', name: 'Poha', regionalNames: <String>['Aval'], householdUnits: <String, double>{'katori': 150}, per100g: _per100);
const FoodOption _curd = FoodOption(id: 'f-curd', name: 'Curd', regionalNames: <String>[]);
const Nutrients _zero = Nutrients(energyKcal: 0, proteinG: 0, carbohydrateG: 0, fatG: 0, fibreG: 0);

class _Saved {
  _Saved(this.eatenAt, this.slot, this.fromScan, this.items, this.planMeal);
  final DateTime eatenAt;
  final MealSlot slot;
  final bool fromScan;
  final List<MealItemInput> items;
  final PlanMealRef? planMeal;
}

class _Meals implements MealsRepository {
  _Meals({this.day, this.plan = const <String, List<PlanDish>>{}, this.hasPlan = true});

  MealDay? day;
  final Map<String, List<PlanDish>> plan;
  final bool hasPlan;
  final List<_Saved> saved = <_Saved>[];
  final List<String> queries = <String>[];

  @override
  Future<List<FoodOption>> searchFoods(String query) async {
    queries.add(query);
    return <FoodOption>[_poha, _curd].where((FoodOption f) => f.name.toLowerCase().contains(query.toLowerCase())).toList();
  }

  @override
  Future<Meal> save({required DateTime eatenAt, required MealSlot slot, required bool fromScan, required List<MealItemInput> items, PlanMealRef? planMeal}) async {
    saved.add(_Saved(eatenAt, slot, fromScan, items, planMeal));
    return Meal(id: 'm1', eatenAt: eatenAt, slot: slot, source: 'manual', items: const <LoggedItem>[], totals: _zero, tags: const <String>[]);
  }

  @override
  Future<MealTimes> mealTimes() async => MealTimes(
        hasPlan: hasPlan,
        planSource: 'dietitian',
        slots: const <MealTime>[
          MealTime(slot: 'breakfast', name: 'Breakfast', time: '08:30', enabled: true),
          MealTime(slot: 'lunch', name: 'Lunch', time: '13:30', enabled: true),
        ],
      );

  @override
  Future<PlanMealToday> planMealToday(String slot) async => PlanMealToday(
        date: '2026-11-30',
        slot: slot,
        name: slot == 'breakfast' ? 'Breakfast' : 'Lunch',
        planSource: 'dietitian',
        logSlot: slot == 'breakfast' ? MealSlot.breakfast : MealSlot.lunch,
        dishes: plan[slot] ?? const <PlanDish>[],
      );

  @override
  Future<MealDay> today() async => day ?? const MealDay(date: '2026-11-30', meals: <Meal>[], totals: _zero, caloriesHidden: false);

  @override
  Future<ScanResult> scan(String photoBase64) async => const ScanUnavailable();
  @override
  Future<List<MealHistoryDay>> history() async => const <MealHistoryDay>[];
  @override
  Future<MealPlan?> mealPlan() async => null;
  @override
  Future<MealTimes> setMealTime(String slot, {String? time, bool? enabled}) async => mealTimes();
}

MealNotifierCopy get _copy => MealNotifierCopy(mealTitle: (String m) => '$m time', mealBody: (String d) => "Today's plan: $d", dayTitle: 'Niraah', dayBody: "Your day's summary is ready");

Meal _meal(MealSlot slot) => Meal(id: 'x', eatenAt: DateTime(2026, 11, 30, 9), slot: slot, source: 'manual', items: const <LoggedItem>[], totals: _zero, tags: const <String>[]);

void main() {
  group('food table figures (spec 010 §6c rule 1)', () {
    test('an amount in a household unit gives an estimate; an unknown unit gives none', () {
      final Nutrients? n = _poha.estimate(2, 'katori'); // 300 g
      expect(n!.energyKcal, 300);
      expect(n.proteinG, 12);
      expect(_poha.estimate(1, 'serving'), isNull);
      expect(_poha.units, <String>['katori', 'serving']);
      expect(_curd.units, portionUnits);
    });

    test('a target range says what is left to reach its lower end', () {
      const TargetRange t = TargetRange(min: 60, max: 75);
      expect(t.left(40), 20);
      expect(t.left(80), 0);
    });

    test('the API reads household units, per-100 g nutrients and day targets', () async {
      final FakeAdapter adapter = FakeAdapter();
      final ApiMealsRepository repo = ApiMealsRepository(fakeApi(adapter));
      adapter.reply(<String, dynamic>{
        'items': <Object>[
          <String, dynamic>{
            'id': 'f1',
            'name': 'Poha',
            'regionalNames': <String>[],
            'householdUnits': <String, dynamic>{'katori': 150},
            'per100g': <String, dynamic>{'energyKcal': 100, 'proteinG': 4, 'carbohydrateG': 20, 'fatG': 2, 'fibreG': 3},
          },
        ],
      });
      final FoodOption f = (await repo.searchFoods('poha')).single;
      expect(f.householdUnits, <String, double>{'katori': 150});
      expect(f.estimate(1, 'katori')!.energyKcal, 150);
      adapter.reply(<String, dynamic>{
        'date': '2026-11-30',
        'meals': <Object>[],
        'totals': <String, dynamic>{'energyKcal': 0, 'proteinG': 0, 'carbohydrateG': 0, 'fatG': 0, 'fibreG': 0},
        'targets': <String, dynamic>{'proteinG': <String, dynamic>{'min': 60, 'max': 75}},
        'caloriesHidden': false,
        'privacyNote': null,
      });
      final MealDay d = await repo.today();
      expect(d.targets['proteinG'], const TargetRange(min: 60, max: 75));
    });
  });

  group('Add by hand (spec 010 §6 rule 3, §6c rule 1)', () {
    testWidgets('search, add a dish, change the amount, choose the meal and save as a manual meal', (WidgetTester t) async {
      final _Meals repo = _Meals();
      await t.pumpApp(ManualMealPage(repository: repo, now: () => DateTime(2026, 11, 30, 9, 15)));
      expect(find.text('Add a dish to save'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey<String>('manual-search')), 'po');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(repo.queries, <String>['po']);
      await t.tap(find.byKey(const ValueKey<String>('food-f-poha')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('About this much'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('About this much'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Lunch'), -200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Lunch'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey<String>('manual-save')), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const ValueKey<String>('manual-save')));
      await t.pumpAndSettle();
      final _Saved s = repo.saved.single;
      expect(s.fromScan, isFalse);
      expect(s.slot, MealSlot.lunch);
      expect(s.items.single.foodId, 'f-poha');
      expect(s.items.single.count, 1.5);
      expect(s.items.single.unit, 'katori');
      expect(s.eatenAt, DateTime(2026, 11, 30, 9, 15));
      expect(s.planMeal, isNull);
    });

    testWidgets('a single letter does not search', (WidgetTester t) async {
      final _Meals repo = _Meals();
      await t.pumpApp(ManualMealPage(repository: repo));
      await t.enterText(find.byKey(const ValueKey<String>('manual-search')), 'p');
      await t.pump(const Duration(milliseconds: 400));
      expect(repo.queries, isEmpty);
      expect(find.text('Type at least 2 letters to search.'), findsOneWidget);
    });
  });

  group('I ate something else (spec 010 §6b rule 4)', () {
    testWidgets('opens Add by hand set to that meal and records it against the plan meal', (WidgetTester t) async {
      final _Meals repo = _Meals(plan: <String, List<PlanDish>>{
        'breakfast': const <PlanDish>[PlanDish(name: 'Upma', count: 1, unit: 'katori', foodId: 'f-upma')],
      });
      await t.pumpApp(TodayPlanPage(repository: repo, now: () => DateTime(2026, 11, 30, 9)));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey<String>('something-else-breakfast')));
      await t.pumpAndSettle();
      expect(find.text('Add a meal by hand'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey<String>('manual-search')), 'curd');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey<String>('food-f-curd')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey<String>('manual-save')), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const ValueKey<String>('manual-save')));
      await t.pumpAndSettle();
      final _Saved s = repo.saved.single;
      expect(s.slot, MealSlot.breakfast);
      expect(s.planMeal, const PlanMealRef(slot: 'breakfast'));
      expect(s.items.single.foodId, 'f-curd');
    });
  });

  group('My day (spec 010 §6c rule 2)', () {
    testWidgets('with targets: eaten of the range and what is left', (WidgetTester t) async {
      const MealDay day = MealDay(
        date: '2026-11-30',
        meals: <Meal>[],
        totals: Nutrients(energyKcal: 900, proteinG: 40, carbohydrateG: 120, fatG: 30, fibreG: 12),
        caloriesHidden: false,
        targets: <String, TargetRange>{'energyKcal': TargetRange(min: 1500, max: 1700), 'proteinG': TargetRange(min: 60, max: 75)},
      );
      await t.pumpApp(const SingleChildScrollView(child: MyDayCard(day: day)));
      expect(find.text('900 kcal of 1500 kcal–1700 kcal'), findsOneWidget);
      expect(find.text('600 kcal left'), findsOneWidget);
      expect(find.text('20 g left'), findsOneWidget);
      expect(find.text('120 g'), findsOneWidget); // carbs, no target
    });

    testWidgets('without targets only what she ate; no invented calorie target', (WidgetTester t) async {
      const MealDay day = MealDay(date: '2026-11-30', meals: <Meal>[], totals: Nutrients(energyKcal: 400, proteinG: 10, carbohydrateG: 50, fatG: 8, fibreG: 4), caloriesHidden: false);
      await t.pumpApp(const SingleChildScrollView(child: MyDayCard(day: day)));
      expect(find.text('400 kcal'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d.* left$')), findsNothing);
      expect(find.text('When your dietitian sets day targets, you will see how much is left here.'), findsOneWidget);
    });

    testWidgets('calorie content hidden: no energy line (§6 rule 7)', (WidgetTester t) async {
      const MealDay day = MealDay(date: '2026-11-30', meals: <Meal>[], totals: Nutrients(proteinG: 10, carbohydrateG: 50, fatG: 8, fibreG: 4), caloriesHidden: true);
      await t.pumpApp(const SingleChildScrollView(child: MyDayCard(day: day)));
      expect(find.byKey(const ValueKey<String>('my-day-energyKcal')), findsNothing);
      expect(find.text('Energy'), findsNothing);
    });
  });

  group('notes scheduled on the phone (spec 010 §6b rules 2, 5; §6c rules 3, 4)', () {
    final DateTime morning = DateTime(2026, 11, 30, 7);
    Future<List<PlannedNote>> plan(_Meals repo, {DateTime? now, bool summaryOn = true}) async {
      final MealTimes times = await repo.mealTimes();
      return planNotes(
        now: now ?? morning,
        times: times,
        plan: <String, PlanMealToday>{for (final MealTime m in times.slots) m.slot: await repo.planMealToday(m.slot)},
        day: await repo.today(),
        summaryTime: '21:00',
        summaryOn: summaryOn,
        copy: _copy,
      );
    }

    test('a reminder for each coming plan meal with its dishes; never numbers', () async {
      final List<PlannedNote> n = await plan(_Meals(plan: <String, List<PlanDish>>{
        'breakfast': const <PlanDish>[PlanDish(name: 'Poha', count: 1, unit: 'katori'), PlanDish(name: 'Curd', count: 1, unit: 'katori')],
        'lunch': const <PlanDish>[PlanDish(name: 'Dal', count: 1, unit: 'katori')],
      }));
      expect(n.map((PlannedNote x) => x.title), <String>['Breakfast time', 'Lunch time']);
      expect(n.first.body, "Today's plan: Poha, Curd");
      expect(n.first.at, DateTime(2026, 11, 30, 8, 30));
      expect(n.first.route, '/meal-plan/today?slot=breakfast');
      expect(n.any((PlannedNote x) => RegExp(r'\d').hasMatch(x.body)), isFalse);
    });

    test('no reminder for a meal already logged, a time that has passed, or a meal without dishes', () async {
      final _Meals repo = _Meals(
        plan: <String, List<PlanDish>>{'breakfast': const <PlanDish>[PlanDish(name: 'Poha', count: 1, unit: 'katori')]},
        day: MealDay(date: '2026-11-30', meals: <Meal>[_meal(MealSlot.breakfast)], totals: _zero, caloriesHidden: false),
      );
      final List<PlannedNote> n = await plan(repo, now: DateTime(2026, 11, 30, 7));
      expect(n.where((PlannedNote x) => x.id != summaryNoteId), isEmpty); // breakfast logged, lunch has no dishes
      final List<PlannedNote> late = await plan(_Meals(plan: <String, List<PlanDish>>{'breakfast': const <PlanDish>[PlanDish(name: 'Poha', count: 1, unit: 'katori')]}), now: DateTime(2026, 11, 30, 10));
      expect(late, isEmpty);
    });

    test('no plan: no meal reminders', () async {
      expect(await plan(_Meals(hasPlan: false)), isEmpty);
    });

    test('the day summary only on a day she logged something, only while it is still ahead, and only when on', () async {
      final _Meals logged = _Meals(day: MealDay(date: '2026-11-30', meals: <Meal>[_meal(MealSlot.lunch)], totals: _zero, caloriesHidden: false));
      final PlannedNote s = (await plan(logged)).singleWhere((PlannedNote x) => x.id == summaryNoteId);
      expect(s.body, "Your day's summary is ready");
      expect(s.route, '/meals');
      expect(s.at, DateTime(2026, 11, 30, 21));
      expect((await plan(_Meals())).where((PlannedNote x) => x.id == summaryNoteId), isEmpty);
      expect((await plan(logged, summaryOn: false)).where((PlannedNote x) => x.id == summaryNoteId), isEmpty);
      expect((await plan(logged, now: DateTime(2026, 11, 30, 22))).where((PlannedNote x) => x.id == summaryNoteId), isEmpty);
    });
  });
}
