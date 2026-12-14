import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/design/color_schemes.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/playground/sections/actions.dart';
import 'package:tashil_erp/features/playground/sections/containment.dart';
import 'package:tashil_erp/features/playground/sections/feedback.dart';
import 'package:tashil_erp/features/playground/sections/foundations.dart';
import 'package:tashil_erp/features/playground/sections/inputs.dart';
import 'package:tashil_erp/features/playground/sections/navigation.dart';
import 'package:tashil_erp/features/playground/sections/tashil.dart';
import 'package:tashil_erp/features/playground/sections/transitions.dart';

/// Single registry entry pairing a Playground tab with its section builder.
@immutable
class PlaygroundPage {
  const new({
    required this.id,
    required this.icon,
    required this.label,
    required this.builder,
  });

  final String id;
  final IconData icon;
  final String label;
  final Widget Function() builder;
}

Widget _buildFoundationsSection() => const FoundationsSection();
Widget _buildActionsSection() => const ActionsSection();
Widget _buildInputsSection() => const InputsSection();
Widget _buildNavigationSection() => const NavigationSection();
Widget _buildContainmentSection() => const ContainmentSection();
Widget _buildFeedbackSection() => const FeedbackSection();
Widget _buildTransitionsSection() => const TransitionsSection();
Widget _buildTashilSection() => const TashilSection();

/// Component playground: every Material 3 component Tashil uses, rendered
/// with the real app theme. This page is the visual reference for the design
/// rules in `docs/design-system.md`. Toggle dark mode, direction and text
/// size from the app bar to check a component under each condition.
class PlaygroundScreen extends StatefulWidget {
  const new({super.key});

  /// Canonical registry of all Playground pages (single source of truth for
  /// tabs, views, smoke tests, and golden gallery).
  static const List<PlaygroundPage> pages = <PlaygroundPage>[
    PlaygroundPage(
      id: 'foundations',
      icon: Icons.palette_outlined,
      label: 'الأساسيات',
      builder: _buildFoundationsSection,
    ),
    PlaygroundPage(
      id: 'actions',
      icon: Icons.smart_button_outlined,
      label: 'الأزرار',
      builder: _buildActionsSection,
    ),
    PlaygroundPage(
      id: 'inputs',
      icon: Icons.edit_outlined,
      label: 'المدخلات',
      builder: _buildInputsSection,
    ),
    PlaygroundPage(
      id: 'navigation',
      icon: Icons.explore_outlined,
      label: 'التنقل',
      builder: _buildNavigationSection,
    ),
    PlaygroundPage(
      id: 'containment',
      icon: Icons.view_agenda_outlined,
      label: 'الحاويات',
      builder: _buildContainmentSection,
    ),
    PlaygroundPage(
      id: 'feedback',
      icon: Icons.notifications_outlined,
      label: 'التنبيهات',
      builder: _buildFeedbackSection,
    ),
    PlaygroundPage(
      id: 'transitions',
      icon: Icons.animation,
      label: 'الانتقالات',
      builder: _buildTransitionsSection,
    ),
    PlaygroundPage(
      id: 'tashil',
      icon: Icons.point_of_sale_outlined,
      label: 'مكونات تسهيل',
      builder: _buildTashilSection,
    ),
  ];

  static List<(IconData, String)> get tabs => [
    for (final page in pages) (page.icon, page.label),
  ];

  @override
  State<PlaygroundScreen> createState() => _PlaygroundScreenState();
}

class _PlaygroundScreenState extends State<PlaygroundScreen> {
  bool? _dark; // null = follow the app / system
  bool _rtl = true;
  bool _largeText = false;

  static const Map<TashilContrast, String> _contrastNames = {
    TashilContrast.standard: 'عادي',
    TashilContrast.medium: 'متوسط',
    TashilContrast.high: 'عالي',
  };

  @override
  Widget build(BuildContext context) {
    final appDark = Theme.of(context).brightness == Brightness.dark;
    final dark = _dark ?? appDark;
    // Follows the colour source and contrast chosen in the colour section
    // (TashilColorScope above the app).
    final colors = TashilColorController.of(context);
    final contrast = colors.value.contrast;
    final themes = colors.themes;
    final theme = dark ? themes.dark : themes.light;
    final media = MediaQuery.of(context);

    return Theme(
      data: theme,
      child: Directionality(
        textDirection: _rtl ? TextDirection.rtl : TextDirection.ltr,
        child: MediaQuery(
          data: media.copyWith(
            textScaler: _largeText
                ? const TextScaler.linear(1.3)
                : media.textScaler,
          ),
          // Own messenger so snackbars use the playground theme.
          child: ScaffoldMessenger(
            child: DefaultTabController(
              length: PlaygroundScreen.pages.length,
              child: Scaffold(
                appBar: AppBar(
                  title: const Text('مكونات Material 3'),
                  actions: [
                    IconButton(
                      tooltip: dark ? 'الوضع الفاتح' : 'الوضع الداكن',
                      onPressed: () => setState(() => _dark = !dark),
                      icon: Icon(
                        dark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                      ),
                    ),
                    IconButton(
                      tooltip: _rtl ? 'LTR' : 'RTL',
                      onPressed: () => setState(() => _rtl = !_rtl),
                      icon: const Icon(Icons.format_textdirection_r_to_l),
                      isSelected: !_rtl,
                      selectedIcon: const Icon(
                        Icons.format_textdirection_l_to_r,
                      ),
                    ),
                    IconButton(
                      // Cycles the three M3 contrast levels.
                      tooltip: 'التباين: ${_contrastNames[contrast]}',
                      isSelected: contrast != TashilContrast.standard,
                      onPressed: () => colors.update(
                        (s) => s.copyWith(
                          contrast:
                              TashilContrast.values[(contrast.index + 1) %
                                  TashilContrast.values.length],
                        ),
                      ),
                      icon: const Icon(Icons.contrast),
                    ),
                    IconButton(
                      tooltip: 'تكبير الخط',
                      onPressed: () => setState(() => _largeText = !_largeText),
                      isSelected: _largeText,
                      icon: const Icon(Icons.text_increase),
                      selectedIcon: const Icon(Icons.text_decrease),
                    ),
                  ],
                  bottom: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      for (final page in PlaygroundScreen.pages)
                        Tab(icon: Icon(page.icon), text: page.label),
                    ],
                  ),
                ),
                body: TabBarView(
                  children: [
                    for (final page in PlaygroundScreen.pages) page.builder(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
