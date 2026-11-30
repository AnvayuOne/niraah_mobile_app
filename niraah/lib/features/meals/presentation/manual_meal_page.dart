import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/service_locator.dart';
import '../../../design_system/tokens/tokens.dart';
import '../../../design_system/widgets/n_button.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/area/area_access.dart';
import '../../../shared/area/area_widgets.dart';
import '../domain/meals.dart';
import 'meal_widgets.dart';

/// Logging a meal by hand (spec 010 §6 rule 3, §6c rule 1): search the food table, add each dish with its amount in
/// household units, choose the meal and a time today (now, or earlier), see the running totals and save. Nothing is
/// saved before she taps Save. It does not use a scan from her allowance and counts towards her streak.
/// Opened from a plan meal ("I ate something else", §6b rule 4) it is already set to that meal and recorded against it.
class ManualMealPage extends StatefulWidget {
  const ManualMealPage({super.key, this.repository, this.initialSlot, this.planMeal, this.now});

  final MealsRepository? repository;
  final MealSlot? initialSlot;
  final PlanMealRef? planMeal;

  /// For tests.
  final DateTime Function()? now;

  @override
  State<ManualMealPage> createState() => _ManualMealPageState();
}

class _Dish {
  _Dish(this.food) : unit = food.units.first;

  final FoodOption food;
  double count = 1;
  String unit;

  Nutrients? get estimate => food.estimate(count, unit);
}

class _ManualMealPageState extends State<ManualMealPage> {
  late final MealsRepository _repo = widget.repository ?? getIt<MealsRepository>();
  final TextEditingController _query = TextEditingController();
  final List<_Dish> _dishes = <_Dish>[];
  List<FoodOption> _results = const <FoodOption>[];
  Timer? _debounce;
  bool _searching = false;
  bool _saving = false;
  late MealSlot _slot = widget.initialSlot ?? _slotFor(_now());
  late DateTime _eatenAt = _now();

  DateTime _now() => (widget.now ?? DateTime.now)();

  /// A sensible meal for the time of day; she can change it.
  static MealSlot _slotFor(DateTime t) {
    final int h = t.hour;
    if (h < 11) return MealSlot.breakfast;
    if (h < 16) return MealSlot.lunch;
    if (h >= 19) return MealSlot.dinner;
    return MealSlot.snack;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQuery(String q) {
    _debounce?.cancel();
    if (q.trim().length < 2) {
      setState(() {
        _results = const <FoodOption>[];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(q.trim()));
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final List<FoodOption> r = await _repo.searchFoods(q);
      if (mounted && _query.text.trim() == q) setState(() => _results = r);
    } on Object catch (e) {
      if (mounted) showNote(context, failureText(e, S.of(context).commonLoadError));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _add(FoodOption f) {
    setState(() {
      _dishes.add(_Dish(f));
      _query.clear();
      _results = const <FoodOption>[];
    });
    FocusScope.of(context).unfocus();
  }

  Future<void> _pickTime() async {
    final S s = S.of(context);
    final TimeOfDay? t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_eatenAt));
    if (t == null || !mounted) return;
    final DateTime now = _now();
    final DateTime picked = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    // Any time today, but not in the future (§6c rule 1).
    if (picked.isAfter(now)) {
      showNote(context, s.manualFuture);
      return;
    }
    setState(() => _eatenAt = picked);
  }

  Future<void> _save() async {
    final S s = S.of(context);
    setState(() => _saving = true);
    try {
      await _repo.save(
        eatenAt: _eatenAt,
        slot: _slot,
        fromScan: false,
        items: <MealItemInput>[for (final _Dish d in _dishes) MealItemInput(foodId: d.food.id, count: d.count, unit: d.unit)],
        planMeal: widget.planMeal,
      );
      if (!mounted) return;
      showNote(context, s.mealsSaved);
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (mounted) showNote(context, failureText(e, s.commonLoadError));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    final String locale = Localizations.localeOf(context).toString();
    final List<Nutrients> known = <Nutrients>[for (final _Dish d in _dishes) if (d.estimate != null) d.estimate!];
    return AreaScaffold(
      title: s.manualTitle,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(NSpace.lg, NSpace.md, NSpace.lg, NSpace.xl),
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('manual-search'),
            controller: _query,
            onChanged: _onQuery,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: s.manualSearchHint,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searching ? const Padding(padding: EdgeInsets.all(NSpace.sm), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))) : null,
            ),
          ),
          if (_query.text.trim().isNotEmpty && _query.text.trim().length < 2)
            Padding(padding: const EdgeInsets.only(top: NSpace.xs), child: Text(s.manualSearchShort, style: NType.caption.copyWith(color: NColors.inkMuted))),
          if (_query.text.trim().length >= 2 && !_searching && _results.isEmpty)
            Padding(padding: const EdgeInsets.only(top: NSpace.xs), child: Text(s.mealsSearchNone, style: NType.bodySm.copyWith(color: NColors.inkSecondary))),
          for (final FoodOption f in _results)
            ListTile(
              key: ValueKey<String>('food-${f.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(f.name, style: NType.body.copyWith(color: NColors.inkPrimary)),
              subtitle: f.regionalNames.isEmpty ? null : Text(f.regionalNames.join(', '), style: NType.caption.copyWith(color: NColors.inkMuted)),
              trailing: Icon(Icons.add_circle_outline_rounded, color: NColors.brandRosewood),
              onTap: () => _add(f),
            ),
          const SizedBox(height: NSpace.md),
          Text(s.manualYourMeal, style: NType.h4.copyWith(color: NColors.inkPrimary)),
          const SizedBox(height: NSpace.xs),
          if (_dishes.isEmpty)
            MealCard(color: NColors.surfaceWarm, child: Text(s.manualEmpty, style: NType.bodySm.copyWith(color: NColors.inkSecondary)))
          else
            for (int i = 0; i < _dishes.length; i++) ...<Widget>[
              _DishCard(
                key: ValueKey<String>('dish-$i'),
                dish: _dishes[i],
                onChanged: () => setState(() {}),
                onRemove: () => setState(() => _dishes.removeAt(i)),
              ),
              const SizedBox(height: NSpace.xs),
            ],
          const SizedBox(height: NSpace.md),
          Text(s.mealsSlot, style: NType.h4.copyWith(color: NColors.inkPrimary)),
          const SizedBox(height: NSpace.xs),
          Wrap(
            spacing: NSpace.xs,
            runSpacing: NSpace.xs,
            children: <Widget>[
              for (final MealSlot m in MealSlot.values)
                ChoiceChip(label: Text(slotName(s, m)), selected: _slot == m, onSelected: (_) => setState(() => _slot = m)),
            ],
          ),
          const SizedBox(height: NSpace.md),
          Text(s.manualWhen, style: NType.h4.copyWith(color: NColors.inkPrimary)),
          const SizedBox(height: NSpace.xs),
          OutlinedButton.icon(
            key: const ValueKey<String>('manual-time'),
            onPressed: _pickTime,
            icon: const Icon(Icons.schedule_rounded),
            label: Text(s.manualToday(DateFormat.jm(locale).format(_eatenAt))),
          ),
          if (known.isNotEmpty) ...<Widget>[
            const SizedBox(height: NSpace.md),
            MealCard(
              color: NColors.brandSageLight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(s.manualEstimateTitle, style: NType.h4.copyWith(color: NColors.inkPrimary)),
                  const SizedBox(height: NSpace.xs),
                  NutrientRow(n: addNutrients(known)),
                  const SizedBox(height: NSpace.xs),
                  Text(s.manualEstimateNote, style: NType.caption.copyWith(color: NColors.inkMuted)),
                ],
              ),
            ),
          ],
          const SizedBox(height: NSpace.lg),
          NPrimaryButton(
            key: const ValueKey<String>('manual-save'),
            label: _dishes.isEmpty ? s.manualSaveInactive : s.manualSave,
            loading: _saving,
            onPressed: _dishes.isEmpty || _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _DishCard extends StatelessWidget {
  const _DishCard({required this.dish, required this.onChanged, required this.onRemove, super.key});

  final _Dish dish;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    final Nutrients? n = dish.estimate;
    return MealCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(dish.food.name, style: NType.body.copyWith(color: NColors.inkPrimary, fontWeight: FontWeight.w600))),
              IconButton(tooltip: s.mealsRemove, icon: Icon(Icons.close_rounded, color: NColors.inkMuted), onPressed: onRemove),
            ],
          ),
          Row(
            children: <Widget>[
              IconButton.outlined(
                tooltip: s.manualLess,
                onPressed: dish.count <= 0.5
                    ? null
                    : () {
                        dish.count -= 0.5;
                        onChanged();
                      },
                icon: const Icon(Icons.remove_rounded),
              ),
              SizedBox(
                width: 48,
                child: Text(formatNumber(dish.count), textAlign: TextAlign.center, style: NType.h4.copyWith(color: NColors.inkPrimary)),
              ),
              IconButton.outlined(
                tooltip: s.manualMore,
                onPressed: dish.count >= 20
                    ? null
                    : () {
                        dish.count += 0.5;
                        onChanged();
                      },
                icon: const Icon(Icons.add_rounded),
              ),
              const SizedBox(width: NSpace.sm),
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: dish.unit,
                  items: <DropdownMenuItem<String>>[for (final String u in dish.food.units) DropdownMenuItem<String>(value: u, child: Text(u))],
                  onChanged: (String? u) {
                    if (u == null) return;
                    dish.unit = u;
                    onChanged();
                  },
                ),
              ),
            ],
          ),
          if (n != null) ...<Widget>[const SizedBox(height: NSpace.xxs), NutrientRow(n: n)],
        ],
      ),
    );
  }
}
