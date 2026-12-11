import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/main.dart';
import 'package:myapp/notifications/notification_service.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/organizations/organization_service.dart';
import 'package:latlong2/latlong.dart';

class FakeAuthService implements AuthService {
  @override
  Future<void> setLanguageCode(String code) async {}
  String? resetEmail;
  int resetRequests = 0;
  Future<void> Function(String email)? onPasswordReset;

  @override
  Stream<User?> get authStateChanges => Stream<User?>.value(null);

  @override
  Future<void> createAccount({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> sendPasswordResetEmail(
    String email, {
    ActionCodeSettings? actionCodeSettings,
  }) async {
    resetEmail = email;
    resetRequests++;
    await onPasswordReset?.call(email);
  }

  @override
  Future<void> signInWithGoogle() async {}

  @override
  Future<void> signInWithApple() async {}

  @override
  Future<bool> isAdmin(User user) async => false;

  @override
  Future<void> signOut() async {}
}

class RecordingFirebaseAuth extends Fake implements FirebaseAuth {
  String? resetEmail;
  ActionCodeSettings? resetSettings;

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    resetEmail = email;
    resetSettings = actionCodeSettings;
  }
}

class _SavedUser extends Fake implements User {}

class _SessionAuth extends Fake implements FirebaseAuth {
  User? user = _SavedUser();
  final operations = <String>[];
  @override
  Future<void> setPersistence(Persistence persistence) async {
    expect(persistence, Persistence.NONE);
    operations.add('memory');
  }

  @override
  Future<void> signOut() async {
    operations.add('sign out');
    user = null;
  }

  @override
  Stream<User?> idTokenChanges() {
    operations.add('listen');
    return Stream.value(user);
  }
}

class _RetrySession extends FakeAuthService {
  int attempts = 0;
  @override
  Stream<User?> get authStateChanges => ++attempts == 1
      ? Stream.error(StateError('Storage temporarily unavailable'))
      : Stream.value(null);
}

class FakeNotificationService implements NotificationService {
  @override
  Future<bool> recordOrganizationAreaAlert({
    required String userId,
    required Organization organization,
    required DangerReport report,
  }) async => true;
  @override
  Future<bool> recordNearbyAlert({
    required String userId,
    required DangerReport report,
    required LatLng observedLocation,
    double personalRadiusMeters = 15,
  }) async => true;
  @override
  Future<void> ensureUserProfile({
    required User user,
    required bool isAdmin,
  }) async {}

  @override
  Future<List<AppUserProfile>> loadUsers() async => [];

  @override
  Future<void> markAsRead({
    required String userId,
    required String notificationId,
  }) async {}

  @override
  Future<int> sendNotification({
    required User sender,
    required String title,
    required String body,
    required NotificationAudience audience,
    Set<String> selectedUserIds = const {},
  }) async => 0;

  @override
  Stream<List<InboxNotification>> watchInbox(String userId) => Stream.value([]);

  @override
  Stream<int> watchUnreadCount(String userId) => Stream.value(0);
}

void main() {
  test(
    'a new web page clears the saved account once before exposing auth',
    () async {
      final auth = _SessionAuth();
      final service = FirebaseAuthService(auth);
      expect(await service.authStateChanges.first, isNull);
      final signedIn = auth.user = _SavedUser();
      expect(await service.authStateChanges.first, same(signedIn));
      expect(auth.operations, ['memory', 'sign out', 'listen', 'listen']);
    },
    skip: !kIsWeb,
  );

  testWidgets('a failed session initialization can be retried before login', (
    tester,
  ) async {
    final auth = _RetrySession();
    await tester.pumpWidget(
      MyApp(authService: auth, notificationService: FakeNotificationService()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not start your sign-in session.'), findsOneWidget);
    expect(find.text('Log in'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    expect(auth.attempts, 2);
  });
  test(
    'requests the Firebase hosted reset link for the supplied email',
    () async {
      final firebaseAuth = RecordingFirebaseAuth();
      final authService = FirebaseAuthService(firebaseAuth);

      await authService.sendPasswordResetEmail(' person@example.com ');

      expect(firebaseAuth.resetEmail, 'person@example.com');
      expect(firebaseAuth.resetSettings, isNull);
    },
  );

  testWidgets('starts on the login page', (WidgetTester tester) async {
    await tester.pumpWidget(
      MyApp(
        authService: FakeAuthService(),
        notificationService: FakeNotificationService(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Need an account? Create one'), findsOneWidget);
  });

  testWidgets('can request a password reset email', (
    WidgetTester tester,
  ) async {
    final authService = FakeAuthService();
    final request = Completer<void>();
    authService.onPasswordReset = (_) => request.future;
    await tester.pumpWidget(
      MyApp(
        authService: authService,
        notificationService: FakeNotificationService(),
      ),
    );
    await tester.pumpAndSettle();

    final forgotPassword = find.text('Forgot password?');
    await tester.ensureVisible(forgotPassword);
    await tester.tap(forgotPassword);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('password-reset-email')),
      'person@example.com',
    );
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pump();

    expect(find.text('Sending…'), findsOneWidget);
    expect(find.text('Check your email'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('send-password-reset-email')),
          )
          .onPressed,
      isNull,
    );
    expect(authService.resetRequests, 1);

    request.complete();
    await tester.pumpAndSettle();

    expect(authService.resetEmail, 'person@example.com');
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('password reset link'), findsOneWidget);
    await tester.tap(find.text('Back to log in'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Log in'), findsOneWidget);
  });

  testWidgets('reset errors allow retry without claiming an email was sent', (
    WidgetTester tester,
  ) async {
    final authService = FakeAuthService();
    authService.onPasswordReset = (_) async {
      throw FirebaseAuthException(code: 'network-request-failed');
    };
    await tester.pumpWidget(
      MaterialApp(home: LoginPage(authService: authService)),
    );
    final forgotPassword = find.text('Forgot password?');
    await tester.ensureVisible(forgotPassword);
    await tester.tap(forgotPassword);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('password-reset-email')),
      ' person@example.com ',
    );
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();

    expect(find.text('Check your email'), findsNothing);
    expect(
      find.text('Check your internet connection and try again.'),
      findsOneWidget,
    );
    expect(authService.resetEmail, 'person@example.com');

    authService.onPasswordReset = null;
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();
    expect(authService.resetRequests, 2);
    expect(find.text('Check your email'), findsOneWidget);
  });

  testWidgets('invalid reset addresses and cancellation do not send an email', (
    WidgetTester tester,
  ) async {
    final authService = FakeAuthService();
    await tester.pumpWidget(
      MaterialApp(home: LoginPage(authService: authService)),
    );
    final forgotPassword = find.text('Forgot password?');
    await tester.ensureVisible(forgotPassword);
    await tester.tap(forgotPassword);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('password-reset-email')), '@');
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(authService.resetRequests, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(authService.resetRequests, 0);
  });

  testWidgets('unknown accounts use the same reset confirmation', (
    WidgetTester tester,
  ) async {
    final authService = FakeAuthService();
    authService.onPasswordReset = (_) async {
      throw FirebaseAuthException(code: 'user-not-found');
    };
    await tester.pumpWidget(
      MaterialApp(home: LoginPage(authService: authService)),
    );
    final forgotPassword = find.text('Forgot password?');
    await tester.ensureVisible(forgotPassword);
    await tester.tap(forgotPassword);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('password-reset-email')),
      'unknown@example.com',
    );
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();

    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('If an account exists'), findsOneWidget);
  });

  testWidgets('can switch to account creation', (WidgetTester tester) async {
    await tester.pumpWidget(
      MyApp(
        authService: FakeAuthService(),
        notificationService: FakeNotificationService(),
      ),
    );
    await tester.pumpAndSettle();

    final createAccountLink = find.text('Need an account? Create one');
    await tester.ensureVisible(createAccountLink);
    await tester.tap(createAccountLink);
    await tester.pumpAndSettle();

    expect(find.text('Create an account'), findsOneWidget);
    expect(find.text('Regular account'), findsOneWidget);
    expect(find.text('Manager account'), findsOneWidget);
    expect(find.text('Confirm password'), findsOneWidget);
    expect(find.text('Create regular account'), findsOneWidget);
  });

  testWidgets('reopening reset dialog does not bypass the resend cooldown', (
    WidgetTester tester,
  ) async {
    final authService = FakeAuthService();
    await tester.pumpWidget(
      MaterialApp(home: LoginPage(authService: authService)),
    );
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('password-reset-email')),
      'person@example.com',
    );
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back to log in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('password-reset-email')),
      'person@example.com',
    );
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();
    expect(authService.resetRequests, 1);
    expect(
      find.textContaining('before requesting another email'),
      findsOneWidget,
    );
    expect(find.text('Check your email'), findsNothing);
  });

  testWidgets('pending reset times out and ignores a late completion', (
    WidgetTester tester,
  ) async {
    final authService = FakeAuthService();
    final request = Completer<void>();
    authService.onPasswordReset = (_) => request.future;
    await tester.pumpWidget(
      MaterialApp(home: LoginPage(authService: authService)),
    );
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('password-reset-email')),
      'person@example.com',
    );
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 21));
    await tester.pumpAndSettle();
    expect(find.text('Sending…'), findsNothing);
    expect(find.textContaining('took too long to confirm'), findsOneWidget);
    expect(find.text('Check your email'), findsNothing);
    request.complete();
    await tester.pumpAndSettle();
    expect(find.text('Check your email'), findsNothing);
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();
    expect(authService.resetRequests, 1);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('delivery errors are actionable and do not claim success', (
    WidgetTester tester,
  ) async {
    final authService = FakeAuthService();
    authService.onPasswordReset = (_) async {
      throw FirebaseAuthException(code: 'internal-error');
    };
    await tester.pumpWidget(
      MaterialApp(home: LoginPage(authService: authService)),
    );
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('password-reset-email')),
      'person@example.com',
    );
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('email service could not complete'),
      findsOneWidget,
    );
    expect(find.text('Check your email'), findsNothing);

    authService.onPasswordReset = (_) async {
      throw FirebaseAuthException(code: 'too-many-requests');
    };
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();
    expect(find.textContaining('at least 5 minutes'), findsOneWidget);
    await tester.tap(find.byKey(const Key('send-password-reset-email')));
    await tester.pumpAndSettle();
    expect(authService.resetRequests, 2);
  });
}
