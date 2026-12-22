import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_services.dart';
import 'controllers/alarm_controller.dart';
import 'controllers/app_controller.dart';
import 'firebase_options.dart';
import 'repositories/ai_repository.dart';
import 'repositories/firebase_ai_repository.dart';
import 'repositories/firebase_alarm_repository.dart';
import 'repositories/firebase_review_repository.dart';
import 'repositories/firestore_policy_repository.dart';
import 'repositories/in_memory_policy_repository.dart';
import 'repositories/policy_repository.dart';
import 'repositories/review_repository.dart';
import 'views/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final options = _firebaseOptions();
  if (options == null) {
    // Not set up yet: example data, labelled as such on every screen.
    runApp(const YouthGuideApp());
    return;
  }
  await Firebase.initializeApp(options: options);
  runApp(
    YouthGuideApp(
      policyRepository: FirestorePolicyRepository(),
      guideAi: FirebaseAiRepository.guide(),
      policyAi: FirebaseAiRepository.policy(),
      reviewRepository: const FirebaseReviewRepository(),
      alarmRepository: FirebaseAlarmRepository(),
    ),
  );
}

/// Null only when `flutterfire configure` has not covered this platform.
/// Once configured, failures are shown and never replaced with example data.
FirebaseOptions? _firebaseOptions() {
  try {
    return DefaultFirebaseOptions.currentPlatform;
  } on UnsupportedError {
    return null;
  }
}

class YouthGuideApp extends StatefulWidget {
  const YouthGuideApp({
    super.key,
    this.policyRepository = const InMemoryPolicyRepository(),
    this.guideAi = const ExampleAiRepository(),
    this.policyAi = const ExampleAiRepository(),
    this.reviewRepository = const UnavailableReviewRepository(),
    this.alarmRepository = const UnsupportedAlarmRepository(),
    this.appController,
  });

  final PolicyRepository policyRepository;
  final AiRepository guideAi;
  final AiRepository policyAi;
  final ReviewRepository reviewRepository;
  final AlarmRepository alarmRepository;
  final AppController? appController;

  @override
  State<YouthGuideApp> createState() => _YouthGuideAppState();
}

class _YouthGuideAppState extends State<YouthGuideApp> {
  late final _alarms = AlarmController(widget.alarmRepository);

  @override
  void dispose() {
    _alarms.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF4263EB);
    const lightBlue = Color(0xFFEDF1FF);
    final colors = ColorScheme.fromSeed(
      seedColor: blue,
      primary: blue,
      onPrimary: Colors.white,
      primaryContainer: lightBlue,
      onPrimaryContainer: blue,
      secondary: blue,
      surface: Colors.white,
      onSurface: const Color(0xFF202631),
      onSurfaceVariant: const Color(0xFF606875),
      outline: const Color(0xFFB9C0CD),
      outlineVariant: const Color(0xFFE6E9EF),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Color(0xFFCDD2DC)),
    );
    final app = MaterialApp(
      title: '청년 맞춤 정책 가이드',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        scaffoldBackgroundColor: Colors.white,
        appBarTheme: const AppBarThemeData(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF202631),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFFE6E9EF),
          thickness: 1,
          space: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: blue, width: 1.5),
          ),
          errorMaxLines: 3,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 54),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: Colors.white,
          selectedColor: lightBlue,
          checkmarkColor: blue,
          side: const BorderSide(color: Color(0xFFE0E4ED)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        listTileTheme: const ListTileThemeData(iconColor: blue),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          indicatorColor: lightBlue,
          indicatorShape: const _CompactNavigationIndicatorShape(),
          height: 68,
          labelPadding: const EdgeInsets.only(top: 2),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            return TextStyle(
              color: states.contains(WidgetState.selected)
                  ? colors.onSurface
                  : colors.onSurfaceVariant,
              fontSize: 11.5,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w600
                  : FontWeight.w500,
              height: 1.1,
            );
          }),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF252B36),
          contentTextStyle: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
          actionTextColor: const Color(0xFFB8C5FF),
          disabledActionTextColor: const Color(0xFF8B93A3),
          elevation: 8,
          insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      home: HomeScreen(
        policyRepository: widget.policyRepository,
        appController: widget.appController,
      ),
    );
    return AppServices(
      policyRepository: widget.policyRepository,
      guideAi: widget.guideAi,
      policyAi: widget.policyAi,
      reviewRepository: widget.reviewRepository,
      alarms: _alarms,
      child: app,
    );
  }
}

class _CompactNavigationIndicatorShape extends ShapeBorder {
  const _CompactNavigationIndicatorShape();

  static const _insets = EdgeInsets.symmetric(horizontal: 4, vertical: 2);

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      const StadiumBorder().getInnerPath(
        _insets.deflateRect(rect),
        textDirection: textDirection,
      );

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      const StadiumBorder().getOuterPath(
        _insets.deflateRect(rect),
        textDirection: textDirection,
      );

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}
