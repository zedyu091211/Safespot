import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:latlong2/latlong.dart';

import 'app_config.dart';
import 'auth/password_reset_guard.dart';
import 'l10n/app_language.dart';
import 'firebase_options.dart';
import 'map/community_map_page.dart';
import 'map/nearby_danger_monitor.dart';
import 'notifications/notification_screens.dart';
import 'notifications/notification_service.dart';
import 'reports/danger_report_service.dart';
import 'reports/report_screens.dart';
import 'organizations/organization_service.dart';
import 'organizations/organization_screen.dart';
import 'organizations/organization_area_monitor.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final language = AppLanguage(store: PreferenceLanguageStore());
  await language.load();

  runApp(
    MyApp(
      language: language,
      authService: FirebaseAuthService(FirebaseAuth.instance),
      notificationService: FirebaseNotificationService(
        FirebaseFirestore.instance,
      ),
      organizationService: FirebaseOrganizationService(
        FirebaseFirestore.instance,
      ),
    ),
  );
}

abstract class AuthService {
  Future<void> setLanguageCode(String code);
  Stream<User?> get authStateChanges;

  Future<void> signIn({required String email, required String password});

  Future<void> createAccount({required String email, required String password});

  Future<void> sendPasswordResetEmail(
    String email, {
    ActionCodeSettings? actionCodeSettings,
  });

  Future<void> signInWithGoogle();

  Future<void> signInWithApple();

  Future<bool> isAdmin(User user);

  Future<void> signOut();
}

class FirebaseAuthService implements AuthService {
  FirebaseAuthService(this._auth);

  final FirebaseAuth _auth;
  // Web sign-in uses Firebase's popup and needs no native Google client.
  late final GoogleSignIn _googleSignIn = GoogleSignIn();
  Future<void>? _webSession;
  @override
  Future<void> setLanguageCode(String code) => _auth.setLanguageCode(code);

  @override
  Stream<User?> get authStateChanges =>
      kIsWeb ? _webAuthStateChanges() : _auth.idTokenChanges();

  Stream<User?> _webAuthStateChanges() async* {
    try {
      await (_webSession ??= _startWebSession());
    } catch (_) {
      _webSession = null;
      rethrow;
    }
    yield* _auth.idTokenChanges();
  }

  Future<void> _startWebSession() async {
    // Migrating to memory can restore the previous version's saved user.
    // Clear that user before the first auth event can reach the home screen.
    await _auth.setPersistence(Persistence.NONE);
    await _auth.signOut();
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    await _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  @override
  Future<void> createAccount({
    required String email,
    required String password,
  }) async {
    await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
  }

  @override
  Future<void> sendPasswordResetEmail(
    String email, {
    ActionCodeSettings? actionCodeSettings,
  }) {
    // Firebase generates the single-use link and uses the project's email
    // template and hosted password-reset page.
    return _auth.sendPasswordResetEmail(
      email: email.trim(),
      actionCodeSettings: actionCodeSettings,
    );
  }

  @override
  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _auth.signInWithPopup(GoogleAuthProvider());
      return;
    }

    final googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      return;
    }

    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    await _auth.signInWithCredential(credential);
  }

  @override
  Future<void> signInWithApple() async {
    final provider = OAuthProvider('apple.com');
    if (kIsWeb) {
      await _auth.signInWithPopup(provider);
    } else {
      await _auth.signInWithProvider(provider);
    }
  }

  @override
  Future<bool> isAdmin(User user) async {
    final isTemporarySuperAdmin =
        user.email?.trim().toLowerCase() == superAdminEmail;
    if (isTemporarySuperAdmin) {
      return true;
    }

    // Forcing a refresh here emits another idTokenChanges event and can
    // repeatedly restart the signed-in screen while checking permissions.
    final claims = (await user.getIdTokenResult()).claims;
    return claims?['admin'] == true || claims?['role'] == 'admin';
  }

  @override
  Future<void> signOut() async {
    if (!kIsWeb) {
      await _googleSignIn.signOut();
    }
    await _auth.signOut();
  }
}

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    this.authService,
    this.notificationService,
    this.language,
    this.organizationService,
  });

  final AuthService? authService;
  final NotificationService? notificationService;
  final AppLanguage? language;
  final OrganizationService? organizationService;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final _language = widget.language ?? AppLanguage();
  late final _service =
      widget.authService ?? FirebaseAuthService(FirebaseAuth.instance);
  late final _notifications =
      widget.notificationService ??
      FirebaseNotificationService(FirebaseFirestore.instance);
  @override
  void initState() {
    super.initState();
    _language.addListener(_syncLanguage);
    _syncLanguage();
  }

  void _syncLanguage() {
    unawaited(
      _service.setLanguageCode(_language.code).catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    _language.removeListener(_syncLanguage);
    if (widget.language == null) _language.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LanguageScope(
      language: _language,
      child: AnimatedBuilder(
        animation: _language,
        builder: (context, _) => MaterialApp(
          locale: _language.locale,
          supportedLocales: const [Locale('en'), Locale('zh'), Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF1185E8),
            ),
            scaffoldBackgroundColor: const Color(0xFFF4F8FC),
            useMaterial3: true,
          ),
          home: AuthGate(
            authService: _service,
            notificationService: _notifications,
            organizationService: widget.organizationService,
          ),
        ),
      ),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.authService,
    required this.notificationService,
    this.organizationService,
  });

  final AuthService authService;
  final NotificationService notificationService;
  final OrganizationService? organizationService;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late Stream<User?> _auth;
  Future<bool>? _role;
  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    _auth = widget.authService.authStateChanges.map((user) {
      _role = user == null
          ? null
          : widget.authService
                .isAdmin(user)
                .timeout(const Duration(seconds: 8));
      return user;
    });
  }

  @override
  void didUpdateWidget(covariant AuthGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authService != widget.authService) _subscribe();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _auth,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppText('Could not start your sign-in session.'),
                  TextButton(
                    onPressed: () => setState(_subscribe),
                    child: const AppText('Retry'),
                  ),
                ],
              ),
            ),
          );
        }

        final user = snapshot.data;
        if (user == null) {
          return LoginPage(authService: widget.authService);
        }

        return FutureBuilder<bool>(
          future: _role,
          builder: (context, adminSnapshot) {
            if (adminSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            return SafeSpotHomeScreen(
              key: ValueKey(user.uid),
              authService: widget.authService,
              notificationService: widget.notificationService,
              organizationService: widget.organizationService,
              user: user,
              isAdmin: adminSnapshot.data ?? false,
            );
          },
        );
      },
    );
  }
}

enum AccountType { normal, admin }

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.authService});

  final AuthService authService;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _passwordResetGuard = PasswordResetGuard();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isCreatingAccount = false;
  AccountType _selectedAccountType = AccountType.normal;
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final email = _emailController.text.trim();
      final password = _passwordController.text;

      if (_isCreatingAccount) {
        await widget.authService.createAccount(
          email: email,
          password: password,
        );
      } else {
        await widget.authService.signIn(email: email, password: password);
      }
    } on FirebaseAuthException catch (error) {
      _showError(_messageForAuthError(error));
    } catch (_) {
      _showError('Something went wrong. Please try again.');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _forgotPassword() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PasswordResetDialog(
        initialEmail: _emailController.text.trim(),
        authService: widget.authService,
        requestGuard: _passwordResetGuard,
      ),
    );
  }

  Future<void> _signInWithExternalProvider(
    Future<void> Function() signIn,
    String fallbackMessage,
  ) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await signIn();
    } on FirebaseAuthException catch (error) {
      _showError(_messageForAuthError(error));
    } catch (_) {
      _showError(fallbackMessage);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showError(String message) {
    if (mounted) {
      setState(() => _errorMessage = message);
    }
  }

  String _messageForAuthError(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
        return 'Enter a valid email address.';
      case 'invalid-credential':
      case 'user-not-found':
      case 'wrong-password':
        return 'The email or password is incorrect.';
      case 'email-already-in-use':
        return 'An account already exists for this email.';
      case 'weak-password':
        return 'Choose a stronger password.';
      case 'network-request-failed':
        return 'Check your internet connection and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait and try again.';
      case 'popup-closed-by-user':
        return 'Google sign-in was cancelled.';
      case 'operation-not-allowed':
        return 'This sign-in method is not enabled in Firebase.';
      default:
        return 'Authentication failed. Please try again.';
    }
  }

  void _toggleMode() {
    setState(() {
      _isCreatingAccount = !_isCreatingAccount;
      _selectedAccountType = AccountType.normal;
      _errorMessage = null;
      _confirmPasswordController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerRight,
                      child: LanguagePicker(),
                    ),
                    Image.asset(
                      'images/safespot_logo.png',
                      height: 240,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 12),
                    AppText(
                      _isCreatingAccount ? 'Create an account' : 'Welcome back',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    AppText(
                      _isCreatingAccount
                          ? 'Sign up to continue to SafeSpot.'
                          : 'Log in to continue to SafeSpot.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 28),
                    if (_isCreatingAccount) ...[
                      const AppText(
                        'Choose an account type',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _AccountTypeCard(
                              icon: Icons.person_outline,
                              title: 'Regular account',
                              subtitle: 'Report concerns',
                              selected:
                                  _selectedAccountType == AccountType.normal,
                              onTap: () => setState(
                                () => _selectedAccountType = AccountType.normal,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _AccountTypeCard(
                              icon: Icons.admin_panel_settings_outlined,
                              title: 'Manager account',
                              subtitle: 'Requires approval',
                              selected:
                                  _selectedAccountType == AccountType.admin,
                              onTap: () => setState(
                                () => _selectedAccountType = AccountType.admin,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_selectedAccountType == AccountType.admin) ...[
                        const SizedBox(height: 10),
                        const AppText(
                          'Manager access must be approved in Firebase before it becomes active.',
                          style: TextStyle(
                            color: Color(0xFF61708E),
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                    ],
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: context.tr('Email'),
                        prefixIcon: const Icon(Icons.email_outlined),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (value) {
                        final email = value?.trim() ?? '';
                        if (email.isEmpty || !email.contains('@')) {
                          return context.tr('Enter a valid email address');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: _isCreatingAccount
                          ? TextInputAction.next
                          : TextInputAction.done,
                      onFieldSubmitted: _isCreatingAccount
                          ? null
                          : (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: context.tr('Password'),
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: context.tr(
                            _obscurePassword
                                ? 'Show password'
                                : 'Hide password',
                          ),
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if ((value ?? '').length < 6) {
                          return context.tr(
                            'Password must be at least 6 characters',
                          );
                        }
                        return null;
                      },
                    ),
                    if (!_isCreatingAccount)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _isLoading ? null : _forgotPassword,
                          child: const AppText('Forgot password?'),
                        ),
                      ),
                    if (_isCreatingAccount) ...[
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _confirmPasswordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: context.tr('Confirm password'),
                          prefixIcon: const Icon(Icons.lock_reset_outlined),
                          border: const OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value != _passwordController.text) {
                            return context.tr('Passwords do not match');
                          }
                          return null;
                        },
                      ),
                    ],
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 16),
                      AppText(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.error),
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 50,
                      child: FilledButton(
                        onPressed: _isLoading ? null : _submit,
                        child: _isLoading
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : AppText(
                                _isCreatingAccount
                                    ? _selectedAccountType == AccountType.admin
                                          ? 'Apply as manager'
                                          : 'Create regular account'
                                    : 'Log in',
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _isLoading
                          ? null
                          : () => _signInWithExternalProvider(
                              widget.authService.signInWithGoogle,
                              'Google sign-in is not available yet. Check Firebase setup.',
                            ),
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const AppText('Continue with Google'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _isLoading
                          ? null
                          : () => _signInWithExternalProvider(
                              widget.authService.signInWithApple,
                              'Apple sign-in is not available yet. Check Firebase setup.',
                            ),
                      icon: const Icon(Icons.apple),
                      label: const AppText('Continue with Apple'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _isLoading ? null : _toggleMode,
                      child: AppText(
                        _isCreatingAccount
                            ? 'Already have an account? Log in'
                            : 'Need an account? Create one',
                      ),
                    ),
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

class _PasswordResetDialog extends StatefulWidget {
  const _PasswordResetDialog({
    required this.initialEmail,
    required this.authService,
    required this.requestGuard,
  });

  final String initialEmail;
  final AuthService authService;
  final PasswordResetGuard requestGuard;

  @override
  State<_PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<_PasswordResetDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  bool _isSending = false;
  String? _requestedEmail;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_requestedEmail != null) {
      return AlertDialog(
        icon: const Icon(Icons.mark_email_read_outlined),
        title: const AppText('Check your email'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                'If an account exists for $_requestedEmail, Firebase will send '
                'an email containing a password reset link. Delivery may take a few minutes.',
              ),
              const SizedBox(height: 16),
              const AppText(
                'Open the link in the email, choose a new password, then '
                'return to SafeSpot and log in with your new password.',
              ),
              const SizedBox(height: 12),
              const AppText(
                'Look for an email from noreply@safespot-38924.firebaseapp.com. '
                'Check spam or junk if it is missing. If you find it there, '
                'mark it as not spam to help future delivery to your mailbox.',
              ),
              const SizedBox(height: 12),
              const AppText(
                'Use the most recent reset email. If the link has expired or '
                'was already used, wait a minute before requesting another one. '
                'Never share your reset link.',
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('Back to log in'),
          ),
        ],
      );
    }

    return PopScope(
      canPop: !_isSending,
      child: AlertDialog(
        title: const AppText('Reset password by email'),
        scrollable: true,
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppText(
                'Enter your account email and we will email you a secure link to choose a new password.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('password-reset-email'),
                controller: _emailController,
                enabled: !_isSending,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.email],
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: context.tr('Email'),
                  prefixIcon: const Icon(Icons.email_outlined),
                  border: const OutlineInputBorder(),
                ),
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                    return context.tr('Enter a valid email address');
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: AppText(
                    _errorMessage!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSending ? null : () => Navigator.pop(context),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            key: const Key('send-password-reset-email'),
            onPressed: _isSending ? null : _submit,
            child: _isSending
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      AppText('Sending…'),
                    ],
                  )
                : const AppText('Email reset link'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (_isSending || !_formKey.currentState!.validate()) return;
    final wait = widget.requestGuard.waitSeconds;
    if (wait > 0) {
      setState(() {
        _errorMessage =
            'Please wait $wait seconds before requesting another '
            'email. Check your inbox and spam folder first.';
      });
      return;
    }

    final email = _emailController.text.trim();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _isSending = true;
      _errorMessage = null;
    });

    try {
      await widget.authService
          .sendPasswordResetEmail(email)
          .timeout(const Duration(seconds: 20));
      widget.requestGuard.hold();
      if (mounted) setState(() => _requestedEmail = email);
    } on TimeoutException {
      // The underlying request may still deliver; don't auto-send duplicates.
      widget.requestGuard.hold();
      if (mounted) {
        setState(() {
          _errorMessage =
              'The request took too long to confirm. It may still '
              'arrive. Check your email, then wait a minute before trying again.';
        });
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      // Match Firebase's email-enumeration protection without claiming delivery.
      if (error.code == 'user-not-found') {
        widget.requestGuard.hold();
        setState(() => _requestedEmail = email);
      } else {
        if (error.code == 'too-many-requests' ||
            error.code == 'quota-exceeded') {
          widget.requestGuard.hold(const Duration(minutes: 5));
        }
        setState(() => _errorMessage = _messageForPasswordResetError(error));
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not send the reset email. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  String _messageForPasswordResetError(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
        return 'Enter a valid email address.';
      case 'network-request-failed':
        return 'Check your internet connection and try again.';
      case 'too-many-requests':
      case 'quota-exceeded':
        return 'Firebase has temporarily limited reset emails. Please wait at '
            'least 5 minutes before trying again. If this continues, contact support.';
      case 'operation-not-allowed':
      case 'invalid-continue-uri':
      case 'unauthorized-continue-uri':
      case 'missing-continue-uri':
        return 'Password reset is currently unavailable. Please contact support.';
      case 'internal-error':
        return 'The email service could not complete the request. Please try '
            'again later or contact support.';
      default:
        return 'Could not send the reset email. Please try again.';
    }
  }
}

class _AccountTypeCard extends StatelessWidget {
  const _AccountTypeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        constraints: const BoxConstraints(minHeight: 108),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? primaryColor.withAlpha(20) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? primaryColor : const Color(0xFFD7E0EC),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: selected ? primaryColor : const Color(0xFF61708E),
            ),
            const SizedBox(height: 6),
            AppText(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? primaryColor : const Color(0xFF07142F),
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 3),
            AppText(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF61708E), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class SafeSpotHomeScreen extends StatefulWidget {
  const SafeSpotHomeScreen({
    super.key,
    required this.authService,
    required this.notificationService,
    required this.user,
    required this.isAdmin,
    this.mapPage,
    this.reportService,
    this.organizationService,
  });

  final AuthService authService;
  final NotificationService notificationService;
  final User user;
  final bool isAdmin;
  final Widget? mapPage;
  final DangerReportService? reportService;
  final OrganizationService? organizationService;

  @override
  State<SafeSpotHomeScreen> createState() => _SafeSpotHomeScreenState();
}

class _SafeSpotHomeScreenState extends State<SafeSpotHomeScreen>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  bool _hasOpenedMap = false;
  bool _isSyncingNotifications = false;
  Object? _notificationError;
  Timer? _notificationRetry;
  late Stream<int> _unreadCountStream;
  late final DangerReportService _reportService =
      widget.reportService ??
      FirebaseDangerReportService(FirebaseFirestore.instance);
  LatLng? _focusedReportLocation;
  int _reportFocusRequest = 0;
  int _placesRequest = 0;
  bool _secondaryRouteOpen = false;
  String? _focusedReportId;
  NearbyDangerMonitor? _nearby;
  OrganizationAreaMonitor? _organizationArea;

  NearbyDangerMonitor _nearbyMonitor() => _nearby ??=
      (NearbyDangerMonitor(
          userId: widget.user.uid,
          reports: _reportService,
          notifications: widget.notificationService,
          onAlert: (report) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: AppText(
                  'Danger nearby: ${report.type.label}. Is it still happening?',
                ),
                action: SnackBarAction(
                  label: context.tr('View report on map'),
                  onPressed: () => _showEventOnMap(report.location, report.id),
                ),
              ),
            );
          },
        )
        ..addListener(_nearbyChanged)
        ..loadRadius());

  void _nearbyChanged() {
    if (mounted) setState(() {});
  }

  void _showEventOnMap(LatLng location, String? reportId) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _selectedIndex = 1;
      _hasOpenedMap = true;
      _focusedReportLocation = location;
      _focusedReportId = reportId;
      _reportFocusRequest++;
    });
  }

  late final OrganizationService _organizationService =
      widget.organizationService ??
      FirebaseOrganizationService(FirebaseFirestore.instance);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unreadCountStream = widget.notificationService.watchUnreadCount(
      widget.user.uid,
    );
    unawaited(_syncNotifications());
    if (widget.organizationService != null) {
      _organizationArea = OrganizationAreaMonitor(
        userId: widget.user.uid,
        organizations: widget.organizationService!,
        reports: () => _reportService,
        notifications: widget.notificationService,
        onAlert: (report) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: AppText(
                'Organization area report: ${report.type.label}',
              ),
              action: SnackBarAction(
                label: context.tr('View report on map'),
                onPressed: () => _showEventOnMap(report.location, report.id),
              ),
            ),
          );
        },
      )..addListener(_nearbyChanged);
      _organizationArea!.start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationRetry?.cancel();
    _nearby?.removeListener(_nearbyChanged);
    _nearby?.dispose();
    _organizationArea?.removeListener(_nearbyChanged);
    _organizationArea?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _nearby?.handleAppLifecycle(state);
    _organizationArea?.handleAppLifecycle(state);
    if (state == AppLifecycleState.resumed && _notificationError != null) {
      unawaited(_syncNotifications());
    }
  }

  Future<void> _syncNotifications() async {
    if (_isSyncingNotifications) return;
    _notificationRetry?.cancel();
    setState(() => _isSyncingNotifications = true);
    try {
      await widget.notificationService
          .ensureUserProfile(user: widget.user, isAdmin: widget.isAdmin)
          .timeout(const Duration(seconds: 12));
      if (!mounted) return;
      setState(() {
        if (_notificationError != null) {
          _unreadCountStream = widget.notificationService.watchUnreadCount(
            widget.user.uid,
          );
        }
        _notificationError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _notificationError = error);
      if (isRetryableNotificationError(error)) {
        _notificationRetry = Timer(const Duration(seconds: 30), () {
          if (mounted) unawaited(_syncNotifications());
        });
      }
    } finally {
      if (mounted) setState(() => _isSyncingNotifications = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _buildHomeScaffold();
  }

  Widget _buildHomeScaffold() {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF1285E8),
        foregroundColor: Colors.white,
        centerTitle: true,
        title: AppText(switch (_selectedIndex) {
          1 => 'Map',
          2 => 'Profile',
          _ => widget.isAdmin ? 'Admin Home' : 'Home',
        }),
        actions: [_buildInboxButton()],
      ),
      drawer: _buildDrawer(context),
      body: Column(
        children: [
          if (_notificationError != null)
            Material(
              key: const Key('notification-connection-banner'),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppText(
                        '${notificationErrorMessage(_notificationError!)} You can keep using the app.',
                      ),
                    ),
                    TextButton(
                      key: const Key('retry-notifications'),
                      onPressed: _isSyncingNotifications
                          ? null
                          : _syncNotifications,
                      child: AppText(
                        _isSyncingNotifications ? 'Reconnecting…' : 'Retry',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_nearby?.error != null)
            ListTile(
              dense: true,
              leading: const Icon(Icons.location_off_outlined),
              title: const AppText(
                'Nearby alerts are unavailable. Check your connection and location permission.',
              ),
              trailing: TextButton(
                onPressed: () {
                  if (_nearby!.enabled) {
                    _nearby!.retry();
                  } else {
                    unawaited(() async {
                      try {
                        await _nearby!.currentLocation();
                      } catch (_) {
                        // Keep the availability banner until a valid fix arrives.
                      }
                    }());
                  }
                },
                child: const AppText('Retry'),
              ),
            ),
          if (_organizationArea?.error != null)
            ListTile(
              dense: true,
              leading: const Icon(Icons.school_outlined),
              title: const AppText(
                'Organization area alerts are unavailable. Check your connection and retry.',
              ),
              trailing: TextButton(
                onPressed: _organizationArea!.retry,
                child: const AppText('Retry'),
              ),
            ),
          Expanded(child: _buildBody()),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: _selectTab,
        backgroundColor: const Color(0xFF1285E8),
        selectedItemColor: Colors.white,
        unselectedItemColor: Colors.white70,
        type: BottomNavigationBarType.fixed,
        items: [
          BottomNavigationBarItem(
            icon: const Icon(Icons.home),
            label: context.tr('Home'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(Icons.location_on_outlined),
            label: context.tr('Map'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(Icons.person_outline),
            label: context.tr('Profile'),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    return IndexedStack(
      index: _selectedIndex,
      children: [
        _HomeTab(
          isAdmin: widget.isAdmin,
          onAdminAction: widget.isAdmin ? _openComposer : null,
          onReport: () => _selectTab(1),
        ),
        // Don't request map tiles until the Map tab has actually been opened.
        // Keep its camera alive once opened when navigating to the other tabs.
        _hasOpenedMap
            ? widget.mapPage ??
                  CommunityMapPage(
                    locationService: _nearbyMonitor(),
                    personalRadius: _nearbyMonitor().personalRadius,
                    onPersonalRadiusChanged: _nearbyMonitor().saveRadius,
                    organizations: widget.organizationService,
                    placesRequest: _placesRequest,
                    selectedPlace: _organizationArea?.selectedArea,
                    onDisableLocation: () => _nearby?.disable(),
                    reportService: _reportService,
                    reporterId: widget.user.uid,
                    isActive: _selectedIndex == 1 && !_secondaryRouteOpen,
                    focusLocation: _focusedReportLocation,
                    focusRequest: _reportFocusRequest,
                    focusReportId: _focusedReportId,
                  )
            : const SizedBox.shrink(),
        _ProfileTab(
          user: widget.user,
          isAdmin: widget.isAdmin,
          onReports: _openReportHistory,
          onOrganization: _openOrganization,
        ),
      ],
    );
  }

  void _selectTab(int index) {
    setState(() {
      _selectedIndex = index;
      if (index == 1) _hasOpenedMap = true;
    });
  }

  Widget _buildInboxButton() {
    return StreamBuilder<int>(
      stream: _unreadCountStream,
      builder: (context, snapshot) {
        final unreadCount = snapshot.data ?? 0;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              tooltip: context.tr(
                snapshot.hasError
                    ? 'Notifications unavailable'
                    : 'Notifications',
              ),
              onPressed: _openInbox,
              icon: Icon(
                snapshot.hasError
                    ? Icons.mark_email_unread_outlined
                    : Icons.mail_outline,
                size: 30,
              ),
            ),
            if (unreadCount > 0)
              Positioned(
                right: 5,
                top: 4,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 18,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFF5252),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    unreadCount > 99 ? '99+' : '$unreadCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _openInbox() {
    return _openSubpage(
      (_) => InboxScreen(
        notificationService: widget.notificationService,
        user: widget.user,
        reportServiceBuilder: () => _reportService,
        locate: () => _nearbyMonitor().currentLocation(),
        onShowReport: (notification) =>
            _showEventOnMap(notification.location!, notification.reportId),
        onShowReportOnMap: (location) {
          Navigator.pop(context);
          setState(() {
            _selectedIndex = 1;
            _hasOpenedMap = true;
            _focusedReportLocation = location;
            _focusedReportId = null;
            _reportFocusRequest++;
          });
        },
      ),
    );
  }

  Future<void> _openComposer() {
    return _openSubpage(
      (_) => ComposeNotificationScreen(
        notificationService: widget.notificationService,
        sender: widget.user,
        isSuperAdmin:
            widget.user.email?.trim().toLowerCase() == superAdminEmail,
      ),
    );
  }

  Future<void> _openReportHistory() => _openSubpage(
    (routeContext) => ReportHistoryPage(
      service: _reportService,
      reporterId: widget.user.uid,
      onShowOnMap: (location) {
        Navigator.pop(routeContext);
        setState(() {
          _selectedIndex = 1;
          _hasOpenedMap = true;
          _focusedReportLocation = location;
          _focusedReportId = null;
          _reportFocusRequest++;
        });
      },
    ),
  );

  Future<void> _openOrganization() => _openSubpage(
    (routeContext) => OrganizationScreen(
      onFindPlaces: () {
        Navigator.of(routeContext).pop();
        _placesRequest++;
        _selectTab(1);
      },
      service: _organizationService,
      userId: widget.user.uid,
      isAdmin: widget.isAdmin,
    ),
  );

  Future<void> _openSubpage(WidgetBuilder builder) async {
    setState(() => _secondaryRouteOpen = true);
    try {
      await Navigator.push<void>(context, MaterialPageRoute(builder: builder));
    } finally {
      if (mounted) setState(() => _secondaryRouteOpen = false);
    }
  }

  Drawer _buildDrawer(BuildContext context) {
    final displayName = widget.user.displayName?.trim();

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            UserAccountsDrawerHeader(
              decoration: const BoxDecoration(color: Color(0xFF1285E8)),
              accountName: Text(
                displayName?.isNotEmpty == true
                    ? displayName!
                    : context.tr(
                        widget.isAdmin ? 'Administrator' : 'SafeSpot user',
                      ),
              ),
              accountEmail: Text(widget.user.email ?? ''),
              currentAccountPicture: const CircleAvatar(
                backgroundColor: Colors.white,
                child: Icon(Icons.person, color: Color(0xFF1285E8), size: 32),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: AppText(widget.isAdmin ? 'Admin Home' : 'Home'),
              onTap: () {
                _selectTab(0);
                Navigator.pop(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const AppText('My reports'),
              onTap: () {
                Navigator.pop(context);
                _openReportHistory();
              },
            ),
            if (widget.isAdmin) ...[
              const ListTile(
                leading: Icon(Icons.admin_panel_settings_outlined),
                title: AppText('Administrator access'),
              ),
              ListTile(
                leading: const Icon(Icons.send_outlined),
                title: const AppText('Send notification'),
                onTap: () {
                  Navigator.pop(context);
                  _openComposer();
                },
              ),
            ],
            const Spacer(),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const AppText('Log out'),
              onTap: widget.authService.signOut,
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({
    required this.isAdmin,
    required this.onAdminAction,
    required this.onReport,
  });

  final bool isAdmin;
  final VoidCallback? onAdminAction;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 42, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppText(
            isAdmin
                ? 'Keep your community safe'
                : 'Help keep your community safe',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF07142F),
              fontSize: 30,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          AppText(
            isAdmin
                ? 'Review reports and support your local community.'
                : 'Report a safety concern in your area.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF61708E), fontSize: 21),
          ),
          const SizedBox(height: 38),
          SizedBox(
            height: 106,
            child: FilledButton(
              onPressed: isAdmin ? onAdminAction : onReport,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1285E8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              child: AppText(
                isAdmin ? 'Send Notification' : 'Report a Concern',
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          const SizedBox(height: 34),
          _InfoCard(
            icon: isAdmin ? Icons.assignment_outlined : Icons.shield_outlined,
            title: isAdmin ? 'Review reports' : 'How it works',
            subtitle: isAdmin
                ? 'Help route concerns to the right team.'
                : 'Share details with the right team.',
          ),
          const SizedBox(height: 24),
          _InfoCard(
            icon: isAdmin ? Icons.people_outline : Icons.groups_outlined,
            title: isAdmin ? 'Manage support' : 'Need support?',
            subtitle: isAdmin
                ? 'Manage users and local resources.'
                : 'Find guidance and local resources.',
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 166),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFDCE5F0), width: 2),
      ),
      child: Row(
        children: [
          Icon(icon, size: 68, color: const Color(0xFF1285E8)),
          const SizedBox(width: 24),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF07142F),
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                AppText(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF61708E),
                    fontSize: 18,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileTab extends StatelessWidget {
  const _ProfileTab({
    required this.user,
    required this.isAdmin,
    required this.onReports,
    required this.onOrganization,
  });

  final User user;
  final bool isAdmin;
  final VoidCallback onReports;
  final VoidCallback onOrganization;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Align(alignment: Alignment.centerRight, child: LanguagePicker()),
        const SizedBox(height: 24),
        const CircleAvatar(
          radius: 48,
          backgroundColor: Color(0xFF1285E8),
          child: Icon(Icons.person, color: Colors.white, size: 52),
        ),
        const SizedBox(height: 16),
        Text(
          user.displayName?.isNotEmpty == true
              ? user.displayName!
              : context.tr('SafeSpot user'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          user.email ?? '',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF61708E), fontSize: 17),
        ),
        const SizedBox(height: 28),
        ListTile(
          key: const Key('profile-organization'),
          leading: const Icon(Icons.school_outlined),
          title: const AppText('Organization / school'),
          subtitle: const AppText('Choose / change organization'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOrganization,
        ),
        ListTile(
          leading: const Icon(Icons.badge_outlined, color: Color(0xFF1285E8)),
          title: const AppText('Account type'),
          subtitle: AppText(isAdmin ? 'Administrator' : 'Normal account'),
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        const SizedBox(height: 12),
        ListTile(
          key: const Key('profile-my-reports'),
          leading: const Icon(Icons.history, color: Color(0xFF1285E8)),
          title: const AppText('My reports'),
          subtitle: const AppText(
            'Review, remove flags or extend expired reports',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onReports,
          tileColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ],
    );
  }
}
