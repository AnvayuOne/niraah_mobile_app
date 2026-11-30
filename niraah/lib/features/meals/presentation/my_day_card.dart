import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/meals.dart';
import 'meal_widgets.dart';

/// "My day" (spec 010 §6c rule 2): what she ate today for energy, protein, carbohydrate, fat and fibre. With her
/// dietitian's targets each line shows eaten of the range and what is left; without them only what she ate, because
/// Niraah does not invent a calorie target. Energy is left out when calorie content is hidden for her (§6 rule 7).
class MyDayCard extends StatelessWidget {
  const MyDayCard({required this.day, super.key});

  final MealDay day;

  static double _eaten(Nutrients n, String key) => switch (key) {
        'energyKcal' => n.energyKcal ?? 0,
        'proteinG' => n.proteinG,
        'carbohydrateG' => n.carbohydrateG,
        'fatG' => n.fatG,
        _ => n.fibreG,
      };

  static String _label(S s, String key) => switch (key) {
        'energyKcal' => s.myDayEnergy,
        'proteinG' => s.myDayProtein,
        'carbohydrateG' => s.myDayCarbs,
        'fatG' => s.myDayFat,
        _ => s.myDayFibre,
      };

  static String _amount(String key, double v) => key == 'energyKcal' ? '${v.round()} kcal' : '${formatNumber(double.parse(v.toStringAsFixed(1)))} g';

  static String _range(String key, TargetRange t) {
    if (t.min != null && t.max != null) return '${_amount(key, t.min!)}–${_amount(key, t.max!)}';
    return _amount(key, (t.min ?? t.max)!);
  }

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    final bool hideEnergy = day.caloriesHidden || day.totals.energyKcal == null;
    final List<String> keys = <String>[for (final String k in targetKeys) if (!(k == 'energyKcal' && hideEnergy)) k];
    final bool anyTarget = keys.any((String k) => day.targets[k]?.min != null || day.targets[k]?.max != null);
    return Container(
      key: const ValueKey<String>('my-day'),
      padding: const EdgeInsets.all(NSpace.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(NRadius.xl),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[NColors.brandSageLight, NColors.surfaceCard],
        ),
        border: Border.all(color: NColors.lineDefault.withValues(alpha: 0.6)),
        boxShadow: NShadow.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(header: true, child: Text(s.myDayTitle, style: NType.h3.copyWith(color: NColors.inkPrimary))),
          const SizedBox(height: NSpace.sm),
          for (final String k in keys) _line(s, k),
          const SizedBox(height: NSpace.xs),
          Text(anyTarget ? s.myDayAddMore : s.myDayNoTargets, style: NType.caption.copyWith(color: NColors.inkMuted)),
        ],
      ),
    );
  }

  Widget _line(S s, String key) {
    final double eaten = _eaten(day.totals, key);
    final TargetRange? t = day.targets[key];
    final bool hasTarget = t != null && (t.min != null || t.max != null);
    final double goal = hasTarget ? (t.min ?? t.max)! : 0;
    final double share = hasTarget && goal > 0 ? (eaten / goal).clamp(0, 1).toDouble() : 0;
    final double left = hasTarget ? t.left(eaten) : 0;
    return Padding(
      key: ValueKey<String>('my-day-$key'),
      padding: const EdgeInsets.only(bottom: NSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(_label(s, key), style: NType.body.copyWith(color: NColors.inkPrimary, fontWeight: FontWeight.w600))),
              Text(
                hasTarget ? s.myDayOf(_amount(key, eaten), _range(key, t)) : _amount(key, eaten),
                style: NType.bodySm.copyWith(color: NColors.inkSecondary, fontFeatures: const <FontFeature>[FontFeature.tabularFigures()]),
              ),
            ],
          ),
          if (hasTarget) ...<Widget>[
            const SizedBox(height: NSpace.xxs),
            ClipRRect(
              borderRadius: BorderRadius.circular(NRadius.pill),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 8,
                backgroundColor: NColors.surfaceWarm,
                color: left == 0 ? NColors.statusSuccess : NColors.brandRosewood,
              ),
            ),
            const SizedBox(height: NSpace.xxs),
            Text(
              left == 0 ? s.myDayReached : s.myDayLeft(_amount(key, left)),
              style: NType.caption.copyWith(color: left == 0 ? NColors.statusSuccess : NColors.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}
