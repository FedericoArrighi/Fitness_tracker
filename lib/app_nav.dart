import 'package:flutter/material.dart';

/// What the side menu (wide windows), the home screen and the Today screen
/// share: which part of the app is open, and how to open a part or one of
/// its tabs.
class AppNav {
  /// From this window width on, the four parts are in a menu at the left edge.
  static const double sideMenuWidth = 900;

  /// The part that is open: 0 Today, 1 Training, 2 Nutrition, 3 Me.
  static final ValueNotifier<int> index = ValueNotifier(0);

  /// Set by the home screen while it exists: switches to a part.
  static void Function(int)? select;

  /// Set by the home screen while it exists: opens the search box (Ctrl+K).
  static VoidCallback? search;

  /// Lets the side menu close the screens that are open on top of the home screen.
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// A tab to jump to inside a part (null = nothing waiting). The part picks
  /// it up when it appears and then resets it.
  static final ValueNotifier<int?> trainingTab = ValueNotifier(null);
  static final ValueNotifier<int?> nutritionTab = ValueNotifier(null);
  static final ValueNotifier<int?> meTab = ValueNotifier(null);

  /// Opens a part (1 Training, 2 Nutrition, 3 Me) at one of its tabs.
  /// Training: 0 Overview, 1 Workouts, 2 Lifts, 3 Fitness.
  /// Nutrition: 0 Today, 1 Foods, 2 Recipes, 3 Intake, 4 Targets.
  /// Me: 0 Calendar, 1 Review, 2 Weight, 3 Body, 4 Sleep and activity, 5 Data.
  static void open(int part, [int tab = 0]) {
    if (part == 1) trainingTab.value = tab;
    if (part == 2) nutritionTab.value = tab;
    if (part == 3) meTab.value = tab;
    select?.call(part);
  }
}
