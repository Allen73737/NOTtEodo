import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:notteodo/core/enterprise/sanctuary_error_boundary.dart';
import 'package:notteodo/core/enterprise/enterprise_shortcuts.dart';
import 'package:notteodo/core/widgets/app_drawer.dart';
import 'package:notteodo/core/widgets/homescreen/aesthetic_homescreen_widgets.dart';
import 'package:notteodo/core/widgets/homescreen/aesthetic_widget_models.dart';
import 'package:notteodo/features/settings/presentation/settings_screen.dart';
import 'package:notteodo/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sanctuary Error Boundary Resilience Tests', () {
    testWidgets('SanctuaryErrorBoundary intercepts faults and recovers gracefully', (tester) async {
      final defaultErrorBuilder = ErrorWidget.builder;
      addTearDown(() => ErrorWidget.builder = defaultErrorBuilder);

      final boundaryKey = GlobalKey<SanctuaryErrorBoundaryState>();

      await tester.pumpWidget(
        MaterialApp(
          home: SanctuaryErrorBoundary(
            key: boundaryKey,
            child: const Scaffold(body: Text('Normal Execution')),
          ),
        ),
      );

      expect(find.text('Normal Execution'), findsOneWidget);

      // Trigger diagnostic error report on boundary
      boundaryKey.currentState?.reportError(
        FlutterErrorDetails(exception: Exception('Artificial escapement gear train fault')),
      );
      await tester.pump();

      // Verify the Haute Horlogerie error boundary displays recovery card
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      // Verify recovering from error
      await tester.tap(find.text('Try again'));
      await tester.pump();

      expect(find.text('Normal Execution'), findsOneWidget);

      // Unmount boundary cleanly to invoke dispose()
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('SanctuaryErrorBoundary renders above MaterialApp without Directionality recursion', (tester) async {
      final defaultErrorBuilder = ErrorWidget.builder;
      addTearDown(() => ErrorWidget.builder = defaultErrorBuilder);

      final boundaryKey = GlobalKey<SanctuaryErrorBoundaryState>();
      var shouldThrow = true;
      final recordedErrors = <String>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        recordedErrors.add(details.exceptionAsString());
      };
      addTearDown(() => FlutterError.onError = previousOnError);

      await tester.pumpWidget(
        SanctuaryErrorBoundary(
          key: boundaryKey,
          child: StatefulBuilder(
            builder: (context, setState) {
              if (shouldThrow) {
                throw StateError('Simulated root fault');
              }
              return const Directionality(
                textDirection: TextDirection.ltr,
                child: Text('Recovered Root'),
              );
            },
          ),
        ),
      );

      // Consume the single intentional fault from the test child and verify fallback
      // did not cascade into "No Directionality widget found" or StackOverflowError.
      tester.takeException();
      await tester.pump();

      expect(recordedErrors.where((e) => e.contains('Directionality')), isEmpty);
      // A build fault is reported to admins only: nothing about it is shown to the person.
      expect(find.text('Something went wrong'), findsNothing);
      expect(find.text('Try again'), findsNothing);

      shouldThrow = false;
      boundaryKey.currentState?.resetError();
      await tester.pumpWidget(
        SanctuaryErrorBoundary(
          key: boundaryKey,
          child: StatefulBuilder(
            builder: (context, setState) => const Directionality(
              textDirection: TextDirection.ltr,
              child: Text('Recovered Root'),
            ),
          ),
        ),
      );

      expect(find.text('Recovered Root'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Enterprise Keyboard Shortcuts & Dialog Tests', () {
    testWidgets('EnterpriseShortcutsDialog renders all keybindings clearly', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EnterpriseShortcutsDialog(),
          ),
        ),
      );

      await tester.pump();

      expect(find.text('Command Shortcuts'), findsOneWidget);
      expect(find.text('Universal Search & Command Palette'), findsOneWidget);
      expect(find.text('Enterprise Governance & SOC2 Console'), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
    });
  });

  group('Sanctuary App Drawer Navigation Tests', () {
    testWidgets('AppDrawer renders clean lifestyle items and secure preferences', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: AppDrawer(
                activeIndex: 0,
                isDarkMode: true,
                onToggleDarkMode: (_) {},
                onSelectModule: (_) {},
              ),
            ),
          ),
        ),
      );

      // AppDrawer uses infinite rotation animations (.repeat()), so pump for finite duration
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('Your workspace'), findsOneWidget);
      expect(find.text('Online · synced'), findsOneWidget);
      expect(find.text('Vault', skipOffstage: false), findsOneWidget);
      expect(find.text('Settings', skipOffstage: false), findsOneWidget);
    });

    testWidgets('SettingsScreen houses Interactive Feature Walkthrough and Admin Dashboard houses Enterprise Governance', (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SettingsScreen(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final diagFinder = find.text('Diagnostics & System Tools');
      expect(diagFinder, findsOneWidget);
      await tester.ensureVisible(diagFinder);
      await tester.pumpAndSettle();
      await tester.tap(diagFinder);
      await tester.pumpAndSettle();

      expect(find.text('Interactive Feature Walkthrough'), findsOneWidget);
      expect(find.text("What's New in NOTtEodo"), findsOneWidget);
    });
  });

  group('Sanctuary App Stage Transition Smoke Tests', () {
    testWidgets('NOTtEodoApp boots cleanly at LogoReveal', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const ProviderScope(
          child: NOTtEodoApp(),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(NOTtEodoApp), findsOneWidget);
    });

    testWidgets('NOTtEodoApp handles Android pause/resume privacy shield without errors', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;

      final errors = <String>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(details.exceptionAsString());
      };

      try {
        await tester.pumpWidget(
          const ProviderScope(
            child: SanctuaryErrorBoundary(
              child: NOTtEodoApp(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        // Simulate Recent Apps switch or external file picker pausing the activity.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();

        expect(find.byType(NOTtEodoApp), findsOneWidget);
        expect(find.byIcon(LucideIcons.lock), findsOneWidget);

        // Simulate returning to the app / closing the file picker.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();

        expect(find.byIcon(LucideIcons.lock), findsNothing);
        expect(find.text('Something went wrong'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        tester.takeException();
      } finally {
        FlutterError.onError = previousOnError;
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
      }

      expect(errors, isEmpty);
    });

    testWidgets('MainShellScreen prompts exit confirmation on back press when on Home', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: MainShellScreen(
              isDarkMode: false,
              onToggleDarkMode: (_) {},
              onLogout: () {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Trigger PopScope back invocation
      final popScopeFinder = find.byKey(const ValueKey('sanctuary_shell_pop_scope'));
      expect(popScopeFinder, findsOneWidget);
      final popScope = tester.widget<PopScope>(popScopeFinder);
      popScope.onPopInvokedWithResult?.call(false, null);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Exit NOTtEodo?'), findsOneWidget);
      expect(find.text('Stay'), findsOneWidget);
      expect(find.text('Exit App'), findsOneWidget);

      // Dismiss dialog
      await tester.tap(find.text('Stay'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Exit NOTtEodo?'), findsNothing);
    });

    testWidgets('AestheticHomescreenWidgetCard renders without MediaQuery ancestor', (tester) async {
      for (final editorial in [false, true]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AestheticHomescreenWidgetCard(
                  config: AestheticWidgetConfig(
                    id: 'test-widget-$editorial',
                    type: AestheticWidgetType.stickyNote,
                    editorial: editorial,
                  ),
                  forHomeScreen: true,
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(AestheticHomescreenWidgetCard), findsOneWidget);
      }
    });

    testWidgets('SanctuaryErrorBoundaryState.runDetached ignores offscreen errors', (tester) async {
      final defaultErrorBuilder = ErrorWidget.builder;
      addTearDown(() => ErrorWidget.builder = defaultErrorBuilder);

      final boundaryKey = GlobalKey<SanctuaryErrorBoundaryState>();
      await tester.pumpWidget(
        MaterialApp(
          home: SanctuaryErrorBoundary(
            key: boundaryKey,
            child: const Scaffold(body: Text('Main Content')),
          ),
        ),
      );

      await SanctuaryErrorBoundaryState.runDetached(() async {
        ErrorWidget.builder(FlutterErrorDetails(exception: StateError('Offscreen error')));
      });
      await tester.pump();

      expect(find.text('Main Content'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('MainShellScreen handles pause and resume without triggering SanctuaryErrorBoundary', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;

      final errors = <String>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        errors.add(details.exceptionAsString());
      };

      try {
        await tester.pumpWidget(
          ProviderScope(
            child: SanctuaryErrorBoundary(
              child: MaterialApp(
                home: MainShellScreen(
                  isDarkMode: false,
                  onToggleDarkMode: (_) {},
                  onLogout: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(milliseconds: 200));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Try again'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
        tester.takeException();
      } finally {
        FlutterError.onError = previousOnError;
        tester.view.resetPhysicalSize();
      }

      expect(errors, isEmpty);
    });
  });
}
