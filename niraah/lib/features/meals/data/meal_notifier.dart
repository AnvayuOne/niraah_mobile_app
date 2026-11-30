import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/di/service_locator.dart';
import '../../../shared/constants/route_constants.dart';
import '../domain/meals.dart';

/// The words a notification uses, passed in from the app's strings so this file stays free of BuildContext.
class MealNotifierCopy {
  const MealNotifierCopy({required this.mealTitle, required this.mealBody, required this.dayTitle, required this.dayBody});

  final String Function(String meal) mealTitle;
  final String Function(String dishes) mealBody;
  final String dayTitle;
  final String dayBody;
}

/// Meal-time reminders (spec 010 §6b) and the end-of-day note (§6c rule 3), scheduled on the phone until server push
/// is set up (§6c rule 4; OPEN-QUESTIONS 010-Q31). Calling [refresh] again replaces everything it scheduled.
abstract class MealNotifier {
  /// Sets the copy and what a tap opens (a route).
  Future<void> attach({required MealNotifierCopy copy, required void Function(String route) open});

  /// Re-reads her meal times, today's plan and today's log and schedules what is still to come today.
  Future<void> refresh();

  /// The end-of-day note's time (`HH:MM`) and switch, kept on this phone.
  Future<({String time, bool on})> daySummary();
  Future<void> setDaySummary({String? time, bool? on});
}

/// Does nothing: tests, the sample build, and platforms without notifications.
class SilentMealNotifier implements MealNotifier {
  const SilentMealNotifier();

  @override
  Future<void> attach({required MealNotifierCopy copy, required void Function(String route) open}) async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<({String time, bool on})> daySummary() async => (time: LocalMealNotifier.defaultSummaryTime, on: true);

  @override
  Future<void> setDaySummary({String? time, bool? on}) async {}
}

/// Pure planning, separate from the plugin so it can be tested: what to schedule for today.
class PlannedNote {
  const PlannedNote({required this.id, required this.at, required this.title, required this.body, required this.route});

  final int id;
  final DateTime at;
  final String title;
  final String body;
  final String route;

  @override
  String toString() => 'PlannedNote($id, $at, $title, $route)';
}

/// After she logs a meal: that meal's reminder is dropped and the day summary is set (spec 010 §6b rule 5, §6c rule 3).
void refreshMealNotes() {
  if (getIt.isRegistered<MealNotifier>()) getIt<MealNotifier>().refresh();
}

/// The day-summary note's id; meal reminders use [mealBaseId] + slot index.
const int summaryNoteId = 200;
const int mealBaseId = 100;

/// What to schedule now (spec 010 §6b rules 2, 5; §6c rule 3):
/// - a reminder for each slot whose switch is on, whose time today is still ahead, which has dishes in today's plan,
///   and whose log slot has nothing logged yet today;
/// - the day summary at [summaryTime] when it is on, still ahead, and she logged at least one meal today.
List<PlannedNote> planNotes({
  required DateTime now,
  required MealTimes times,
  required Map<String, PlanMealToday> plan,
  required MealDay? day,
  required String summaryTime,
  required bool summaryOn,
  required MealNotifierCopy copy,
}) {
  DateTime at(String hhmm) => DateTime(now.year, now.month, now.day, int.parse(hhmm.substring(0, 2)), int.parse(hhmm.substring(3, 5)));
  final Set<MealSlot> logged = <MealSlot>{for (final Meal m in day?.meals ?? const <Meal>[]) m.slot};
  final List<PlannedNote> out = <PlannedNote>[];
  if (times.hasPlan) {
    for (int i = 0; i < times.slots.length; i++) {
      final MealTime t = times.slots[i];
      final PlanMealToday? p = plan[t.slot];
      if (!t.enabled || p == null || p.dishes.isEmpty) continue;
      final DateTime when = at(t.time);
      if (!when.isAfter(now)) continue;
      if (logged.contains(p.logSlot)) continue;
      out.add(PlannedNote(
        id: mealBaseId + i,
        at: when,
        title: copy.mealTitle(p.name),
        body: copy.mealBody(<String>[for (final PlanDish d in p.dishes) d.name].join(', ')),
        route: '${RouteConstants.mealPlanToday}?slot=${Uri.encodeQueryComponent(t.slot)}',
      ));
    }
  }
  final DateTime summaryAt = at(summaryTime);
  if (summaryOn && summaryAt.isAfter(now) && (day?.meals.isNotEmpty ?? false)) {
    out.add(PlannedNote(id: summaryNoteId, at: summaryAt, title: copy.dayTitle, body: copy.dayBody, route: RouteConstants.meals));
  }
  return out;
}

class LocalMealNotifier implements MealNotifier {
  LocalMealNotifier(this._repo, {FlutterLocalNotificationsPlugin? plugin, DateTime Function()? clock})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
        _clock = clock ?? DateTime.now;

  static const String defaultSummaryTime = '21:00';
  static const String _kTime = 'day_summary_time';
  static const String _kOn = 'day_summary_on';

  final MealsRepository _repo;
  final FlutterLocalNotificationsPlugin _plugin;
  final DateTime Function() _clock;
  MealNotifierCopy? _copy;
  bool _ready = false;
  bool _asked = false;

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'meal_times',
      'Meal times',
      channelDescription: "Meal-time reminders from your plan and your day's summary",
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    ),
    iOS: DarwinNotificationDetails(),
  );

  @override
  Future<void> attach({required MealNotifierCopy copy, required void Function(String route) open}) async {
    _copy = copy;
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      final TimezoneInfo local = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(local.identifier));
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
        onDidReceiveNotificationResponse: (NotificationResponse r) {
          if (r.payload != null && r.payload!.isNotEmpty) open(r.payload!);
        },
      );
      _ready = true;
      // Opened from a notification while the app was closed.
      final NotificationAppLaunchDetails? launch = await _plugin.getNotificationAppLaunchDetails();
      final String? route = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) && route != null && route.isNotEmpty) open(route);
    } on Object catch (e) {
      // Never block the app on notifications.
      debugPrint('Meal notifications unavailable: $e');
    }
  }

  Future<void> _askOnce() async {
    if (_asked) return;
    _asked = true;
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, badge: false, sound: true);
  }

  @override
  Future<void> refresh() async {
    final MealNotifierCopy? copy = _copy;
    if (!_ready || copy == null) return;
    try {
      final MealTimes times = await _repo.mealTimes();
      final Map<String, PlanMealToday> plan = <String, PlanMealToday>{};
      if (times.hasPlan) {
        for (final MealTime t in times.slots.where((MealTime t) => t.enabled)) {
          try {
            plan[t.slot] = await _repo.planMealToday(t.slot);
          } on Object {
            // A slot without a plan meal today simply gets no reminder.
          }
        }
      }
      MealDay? day;
      try {
        day = await _repo.today();
      } on Object {
        day = null;
      }
      final ({String time, bool on}) summary = await daySummary();
      final List<PlannedNote> notes = planNotes(now: _clock(), times: times, plan: plan, day: day, summaryTime: summary.time, summaryOn: summary.on, copy: copy);
      for (int i = 0; i < 20; i++) {
        await _plugin.cancel(id: mealBaseId + i);
      }
      await _plugin.cancel(id: summaryNoteId);
      if (notes.isEmpty) return;
      await _askOnce();
      for (final PlannedNote n in notes) {
        await _plugin.zonedSchedule(
          id: n.id,
          scheduledDate: tz.TZDateTime.from(n.at, tz.local),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: n.title,
          body: n.body,
          payload: n.route,
        );
      }
    } on Object catch (e) {
      // Not on this server yet, offline, or not signed in: try again next time.
      debugPrint('Meal notifications not scheduled: $e');
    }
  }

  @override
  Future<({String time, bool on})> daySummary() async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      return (time: p.getString(_kTime) ?? defaultSummaryTime, on: p.getBool(_kOn) ?? true);
    } on Object {
      return (time: defaultSummaryTime, on: true);
    }
  }

  @override
  Future<void> setDaySummary({String? time, bool? on}) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    if (time != null) await p.setString(_kTime, time);
    if (on != null) await p.setBool(_kOn, on);
    await refresh();
  }
}
