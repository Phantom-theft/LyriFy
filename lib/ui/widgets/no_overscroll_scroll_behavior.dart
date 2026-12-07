import 'package:material_ui/material_ui.dart';

/// App-wide scroll behavior: clamp at edges, no glow / stretch / bounce.
///
/// Applied on [MaterialApp.scrollBehavior] so every scrollable inherits it.
class NoOverscrollScrollBehavior extends MaterialScrollBehavior {
  const NoOverscrollScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    // No Android glow and no stretching overscroll indicator.
    return child;
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics();
  }
}

/// Physics for lists that still need stretch-to-refresh reachability.
const ScrollPhysics kClampedAlwaysScrollablePhysics =
    AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics());
