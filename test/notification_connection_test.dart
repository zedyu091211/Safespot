import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:myapp/main.dart';
import 'package:myapp/notifications/notification_screens.dart';
import 'package:myapp/notifications/notification_service.dart';

import 'widget_test.dart' show FakeAuthService, FakeNotificationService;

class _TestUser extends Fake implements User {
  @override
  String get uid => 'connection-test-user';
  @override
  String get email => 'connection@example.com';
  @override
  String get displayName => 'Connection test';
}

class _TokenResult extends Fake implements IdTokenResult {
  @override
  Map<String, dynamic> get claims => {'role': 'admin'};
}

class _TokenUser extends _TestUser {
  bool? forcedRefresh;
  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async {
    forcedRefresh = forceRefresh;
    return _TokenResult();
  }
}

class _SignedInAuth extends FakeAuthService {
  final events = StreamController<User?>.broadcast();
  @override
  Stream<User?> get authStateChanges => events.stream;
  @override
  Future<void> signIn({required String email, required String password}) async {
    events.add(_TestUser());
  }
}

class _Notifications extends FakeNotificationService {
  Future<void> Function()? profileRequest;
  int profileCalls = 0;
  int unreadSubscriptions = 0;
  int inboxSubscriptions = 0;
  int accountRequests = 0;
  Stream<List<InboxNotification>> Function()? inboxRequest;
  Future<void> Function()? readRequest;
  Future<List<AppUserProfile>> Function()? usersRequest;

  @override
  Future<void> ensureUserProfile({
    required User user,
    required bool isAdmin,
  }) async {
    profileCalls++;
    await profileRequest?.call();
  }

  @override
  Stream<int> watchUnreadCount(String userId) {
    unreadSubscriptions++;
    return Stream.value(0);
  }

  @override
  Stream<List<InboxNotification>> watchInbox(String userId) {
    inboxSubscriptions++;
    return inboxRequest?.call() ?? Stream.value([]);
  }

  @override
  Future<void> markAsRead({
    required String userId,
    required String notificationId,
  }) async {
    await readRequest?.call();
  }

  @override
  Future<List<AppUserProfile>> loadUsers() async {
    accountRequests++;
    return await usersRequest?.call() ?? [];
  }
}

FirebaseException _offline() => FirebaseException(
  plugin: 'cloud_firestore',
  code: 'unavailable',
  message: 'Failed to get document because the client is offline.',
);

Widget _home(_Notifications notifications) => MaterialApp(
  home: SafeSpotHomeScreen(
    authService: FakeAuthService(),
    notificationService: notifications,
    user: _TestUser(),
    isAdmin: false,
    mapPage: const Center(child: Text('Map remains usable')),
  ),
);

Future<void> _tapTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(BottomNavigationBar),
      matching: find.text(label),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('role checks use the cached token rather than triggering another auth event', () async {
    final user = _TokenUser();
    expect(
      await FirebaseAuthService(RecordingFirebaseAuthForRoles()).isAdmin(user),
      isTrue,
    );
    expect(user.forcedRefresh, isFalse);
  });

  testWidgets('login reaches Home while notification setup is still pending', (
    tester,
  ) async {
    final auth = _SignedInAuth();
    final pendingProfile = Completer<void>();
    final notifications = _Notifications()
      ..profileRequest = () => pendingProfile.future;
    await tester.pumpWidget(
      MyApp(authService: auth, notificationService: notifications),
    );
    auth.events.add(null);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'connection@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'test-password',
    );
    await tester.ensureVisible(find.text('Log in'));
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();

    expect(find.text('Help keep your community safe'), findsOneWidget);
    expect(find.byType(BottomNavigationBar), findsOneWidget);
    expect(find.text('Notification service is not ready'), findsNothing);
    expect(notifications.profileCalls, 1);
    pendingProfile.complete();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.events.close();
  });

  testWidgets(
    'offline startup leaves all tabs usable and a successful retry clears the banner',
    (tester) async {
      final notifications = _Notifications()
        ..profileRequest = () async => throw _offline();
      await tester.pumpWidget(_home(notifications));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('notification-connection-banner')),
        findsOneWidget,
      );
      expect(find.textContaining('Failed to get document'), findsNothing);

      await _tapTab(tester, 'Map');
      expect(find.text('Map remains usable'), findsOneWidget);
      await _tapTab(tester, 'Profile');
      expect(find.text('connection@example.com'), findsOneWidget);
      await _tapTab(tester, 'Home');
      expect(find.text('Help keep your community safe'), findsOneWidget);
      expect(notifications.unreadSubscriptions, 1);

      final retry = Completer<void>();
      notifications.profileRequest = () => retry.future;
      await tester.tap(find.byKey(const Key('retry-notifications')));
      await tester.pump();
      expect(find.text('Reconnecting…'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('retry-notifications')))
            .onPressed,
        isNull,
      );
      expect(notifications.profileCalls, 2);
      retry.complete();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('notification-connection-banner')),
        findsNothing,
      );
      expect(notifications.unreadSubscriptions, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a stalled profile times out without blocking pages and reconnects automatically',
    (tester) async {
      final pending = Completer<void>();
      final notifications = _Notifications()
        ..profileRequest = () => pending.future;
      await tester.pumpWidget(_home(notifications));
      await tester.pumpAndSettle();
      expect(find.text('Help keep your community safe'), findsOneWidget);
      await tester.pump(const Duration(seconds: 13));
      expect(
        find.byKey(const Key('notification-connection-banner')),
        findsOneWidget,
      );
      notifications.profileRequest = null;
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(notifications.profileCalls, 2);
      expect(
        find.byKey(const Key('notification-connection-banner')),
        findsNothing,
      );
      pending.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'permission failures keep the app available without an automatic retry loop',
    (tester) async {
      final notifications = _Notifications()
        ..profileRequest = () async => throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
        );
      await tester.pumpWidget(_home(notifications));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 65));
      expect(notifications.profileCalls, 1);
      expect(find.byType(BottomNavigationBar), findsOneWidget);
      expect(find.textContaining('Please contact support'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'inbox failures show a retry action and recover without another login',
    (tester) async {
      final notifications = _Notifications()
        ..inboxRequest = () => Stream.error(_offline());
      await tester.pumpWidget(
        MaterialApp(
          home: InboxScreen(
            notificationService: notifications,
            user: _TestUser(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Could not load notifications'), findsOneWidget);
      notifications.inboxRequest = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No notifications yet'), findsOneWidget);
      expect(notifications.inboxSubscriptions, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('inbox loading has a bounded wait and can be retried', (
    tester,
  ) async {
    final inbox = StreamController<List<InboxNotification>>.broadcast();
    final notifications = _Notifications()..inboxRequest = () => inbox.stream;
    await tester.pumpWidget(
      MaterialApp(
        home: InboxScreen(
          notificationService: notifications,
          user: _TestUser(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 13));
    expect(find.text('Still connecting'), findsOneWidget);
    notifications.inboxRequest = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No notifications yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await inbox.close();
  });

  testWidgets('messages open even if their read receipt cannot be saved', (
    tester,
  ) async {
    final notifications = _Notifications()
      ..inboxRequest = () => Stream.value([
        InboxNotification(
          id: 'test-message',
          title: 'Version update',
          body: 'You can read this message while offline.',
          senderEmail: 'SafeSpot',
          createdAt: DateTime(2026, 10, 21),
          readAt: null,
        ),
      ]);
    notifications.readRequest = () async => throw _offline();
    await tester.pumpWidget(
      MaterialApp(
        home: InboxScreen(
          notificationService: notifications,
          user: _TestUser(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Version update'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('You can read this message while offline.'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('composer loads account choices lazily and supports retry', (
    tester,
  ) async {
    final notifications = _Notifications()
      ..usersRequest = () async => throw _offline();
    await tester.pumpWidget(
      MaterialApp(
        home: ComposeNotificationScreen(
          notificationService: notifications,
          sender: _TestUser(),
          isSuperAdmin: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(notifications.accountRequests, 0);
    await tester.tap(
      find.byType(DropdownButtonFormField<NotificationAudience>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selected accounts').last);
    await tester.pumpAndSettle();
    expect(find.text('Retry loading accounts'), findsOneWidget);
    notifications.usersRequest = () async => [
      const AppUserProfile(
        uid: 'recipient',
        email: 'recipient@example.com',
        displayName: 'Recipient',
        role: 'user',
      ),
    ];
    await tester.tap(find.text('Retry loading accounts'));
    await tester.pumpAndSettle();
    expect(find.text('Recipient'), findsOneWidget);
    expect(notifications.accountRequests, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class RecordingFirebaseAuthForRoles extends Fake implements FirebaseAuth {}
