import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui' show FontFeature;
import 'app_nav.dart';
import 'db.dart';
import 'nutrients.dart';

/// A text field that only accepts numbers (digits, comma, dot).
Widget numField({
  required TextEditingController controller,
  required String label,
  String? suffix,
  void Function(String)? onChanged,
  void Function(String)? onSubmitted,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      controller: controller,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// Asks for an amount in grams. Enter confirms. Returns null if cancelled.
Future<double?> askGrams(BuildContext context, String title,
    {String initial = '100', List<double> recent = const []}) {
  final ctl = TextEditingController(text: initial);
  // Select the default text so typing replaces it.
  ctl.selection = TextSelection(baseOffset: 0, extentOffset: ctl.text.length);
  return showDialog<double>(
    context: context,
    builder: (context) {
      void submit() {
        final g = parseNum(ctl.text);
        if (g != null && g > 0) Navigator.pop(context, g);
      }

      return AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctl,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => submit(),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Amount', suffixText: 'g'),
            ),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Your recent amounts', style: TextStyle(fontSize: 12)),
              Wrap(
                spacing: 6,
                children: [
                  for (final g in recent)
                    ActionChip(
                      label: Text('${rawNum(g)} g'),
                      onPressed: () => Navigator.pop(context, g),
                    ),
                ],
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(onPressed: submit, child: const Text('OK')),
        ],
      );
    },
  );
}

/// Keeps a page of a tab view alive, so that it is not rebuilt (and does not
/// reload its data) every time you switch tabs.
class KeepAlivePage extends StatefulWidget {
  final Widget child;
  const KeepAlivePage({super.key, required this.child});

  @override
  State<KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// A screen with an app bar and tabs. Pages are built when first opened and
/// then kept; a page is rebuilt (reloading its data) when you come back to it
/// after data changed elsewhere in the app.
class SectionTabs extends StatefulWidget {
  final String title;
  final List<String> tabs;
  final List<Widget Function(BuildContext)> pages;
  final List<Widget> actions;

  /// A tab number to switch to (see AppNav); reset to null once it was used.
  final ValueNotifier<int?>? jumpTo;
  const SectionTabs({
    super.key,
    required this.title,
    required this.tabs,
    required this.pages,
    this.actions = const [],
    this.jumpTo,
  });

  @override
  State<SectionTabs> createState() => _SectionTabsState();
}

class _SectionTabsState extends State<SectionTabs>
    with SingleTickerProviderStateMixin {
  late final TabController _tc;
  late final List<int> _keys;
  late final List<int> _stamps;

  @override
  void initState() {
    super.initState();
    final first = _pendingJump();
    _tc = TabController(
        length: widget.tabs.length, vsync: this, initialIndex: first < 0 ? 0 : first);
    if (first >= 0) widget.jumpTo!.value = null;
    _keys = List.filled(widget.tabs.length, 0);
    _stamps = List.filled(widget.tabs.length, AppDb.stamp);
    _tc.addListener(_onTab);
    widget.jumpTo?.addListener(_onJump);
  }

  /// The tab waiting to be opened, or -1.
  int _pendingJump() {
    final t = widget.jumpTo?.value;
    return (t != null && t >= 0 && t < widget.tabs.length) ? t : -1;
  }

  void _onJump() {
    final t = _pendingJump();
    if (t < 0) return;
    widget.jumpTo!.value = null;
    _tc.animateTo(t);
  }

  void _onTab() {
    if (_tc.indexIsChanging) return;
    final i = _tc.index;
    if (_stamps[i] != AppDb.stamp) {
      setState(() {
        _keys[i]++;
        _stamps[i] = AppDb.stamp;
      });
    }
  }

  @override
  void dispose() {
    widget.jumpTo?.removeListener(_onJump);
    _tc.removeListener(_onTab);
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          ...widget.actions,
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Search (Ctrl+K)',
            onPressed: () => AppNav.search?.call(),
          ),
        ],
        bottom: TabBar(
          controller: _tc,
          isScrollable: widget.tabs.length > 3,
          tabs: [for (final t in widget.tabs) Tab(text: t)],
        ),
      ),
      body: TabBarView(
        controller: _tc,
        // switching by tapping the tabs only, so that swiping on a chart
        // does not change the tab
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (var i = 0; i < widget.pages.length; i++)
            KeepAlivePage(
              key: ValueKey('page$i-${_keys[i]}'),
              child: widget.pages[i](context),
            ),
        ],
      ),
    );
  }
}

/// What a list shows when it has nothing in it yet: a round icon, a title and
/// a hint what to do.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? hint;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.hint,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOut,
          builder: (context, v, child) => Opacity(opacity: v, child: child),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 40, color: cs.onPrimaryContainer),
              ),
              const SizedBox(height: 16),
              Text(title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium),
              if (hint != null) ...[
                const SizedBox(height: 6),
                Text(hint!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant)),
              ],
              if (action != null) ...[const SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// A rounded progress bar that grows to its value (0 to 1) when it appears.
class SoftBar extends StatelessWidget {
  final double value;
  final Color? color;
  final double height;
  const SoftBar({super.key, required this.value, this.color, this.height = 8});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final target = value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: target),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: LinearProgressIndicator(
          value: v,
          minHeight: height,
          color: color ?? cs.primary,
          backgroundColor: cs.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

/// A number that counts up to its value when it appears and counts to the new
/// value when it changes. [format] turns the running number into text.
class CountUp extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle? style;
  final Duration duration;
  const CountUp({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.duration = const Duration(milliseconds: 800),
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, child) => Text(
        format(v),
        // digits of the same width, so the number does not jitter while counting
        style: (style ?? DefaultTextStyle.of(context).style)
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}
