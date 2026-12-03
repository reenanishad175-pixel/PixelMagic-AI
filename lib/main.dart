// ignore_for_file: deprecated_member_use

import 'dart:io';
import 'dart:math';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'pro_editors.dart';
import 'local_downloads.dart';
import 'local_background_remover.dart';
import 'pixelmagic_ai_studio.dart';
import 'gemini_chat_screen.dart';
import 'media_tools.dart';
import 'design_studio.dart';
import 'pdf_editor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const supabaseUrl = 'https://lmpvwgzpyprsqxcxecss.supabase.co';
const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Render Flutter's first frame immediately. Network/backend and optional
  // SDK initialization must never hold the Android launch screen open.
  runApp(const PixelMagicApp());
}

class PixelMagicApp extends StatelessWidget {
  const PixelMagicApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'PixelMagic AI',
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0B0D16),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF18C6B8), brightness: Brightness.dark),
      textTheme: GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme),
      useMaterial3: true,
      inputDecorationTheme: const InputDecorationTheme(
        filled: true, fillColor: Color(0xFF111F2B),
        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
      ),
    ),
    home: const StartupGate(),
  );
}

class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  late final Future<String?> _startup;

  @override
  void initState() {
    super.initState();
    _startup = _initializeBackend();
  }

  Future<String?> _initializeBackend() async {
    if (supabaseKey.isEmpty) return null;
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseKey,
      ).timeout(const Duration(seconds: 15));
      // Ads are deliberately excluded from startup while diagnosing the
      // Android launch freeze. They can be initialized when an ad is needed.
      return null;
    } catch (e) {
      return 'Supabase initialization failed or timed out: $e';
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _startup,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PixelMagicLogo(size: 76),
                SizedBox(height: 18),
                Text('PixelMagic AI', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                SizedBox(height: 18),
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Starting securely…'),
              ],
            ),
          ),
        );
      }
      final error = snapshot.data;
      if (error != null) return StartupErrorScreen(message: error);
      return supabaseKey.isEmpty ? const SetupScreen() : const AuthGate();
    },
  );
}


class PixelMagicLogo extends StatelessWidget {
  final double size;
  final bool wordmark;
  const PixelMagicLogo({super.key, this.size = 64, this.wordmark = false});

  @override
  Widget build(BuildContext context) {
    final mark = ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: Image.asset(
        'assets/pixelmagic_logo.jpg',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
      ),
    );
    if (!wordmark) return mark;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      mark,
      const SizedBox(width: 14),
      const Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('PixelMagic AI', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -0.8)),
        Text('AI CREATIVE STUDIO', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 2.0, color: Color(0xFF55DCCB))),
      ]),
    ]);
  }
}

class StartupErrorScreen extends StatelessWidget {
  final String message;
  const StartupErrorScreen({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PixelMagicLogo(size: 76),
            const SizedBox(height: 18),
            const Text('PixelMagic AI', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            const Text('App startup could not finish. Please check your internet connection and reopen the app.', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.orangeAccent, fontSize: 11)),
          ],
        ),
      ),
    ),
  );
}

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(child: Padding(
      padding: EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        PixelMagicLogo(size: 76),
        SizedBox(height: 18),
        Text('PixelMagic AI', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        SizedBox(height: 12),
        Text('App setup is being completed. Please install the latest test build.', textAlign: TextAlign.center),
      ]),
    )),
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: Supabase.instance.client.auth.onAuthStateChange,
    builder: (context, snapshot) {
      if (snapshot.data?.event == AuthChangeEvent.passwordRecovery) {
        return const PasswordRecoveryScreen();
      }
      return Supabase.instance.client.auth.currentSession == null
          ? const LoginScreen()
          : const HomeScreen();
    },
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  final password = TextEditingController();
  bool creating = false, busy = false, usePhone = false;
  String? error;
  String? notice;

  String get normalizedPhone {
    final digits = phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('91') && digits.length == 12) return '+$digits';
    if (digits.length == 10) return '+91$digits';
    return '';
  }

  Future<void> submit() async {
    FocusScope.of(context).unfocus();
    setState(() { busy = true; error = null; notice = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (creating) {
        if (email.text.trim().isEmpty || !email.text.contains('@')) {
          throw const AuthException('Please enter a valid email address.');
        }
        if (normalizedPhone.isEmpty) {
          throw const AuthException('Please enter a valid 10-digit Indian mobile number.');
        }
        if (password.text.length < 6) {
          throw const AuthException('Password must be at least 6 characters.');
        }
        if (name.text.trim().isEmpty) {
          throw const AuthException('Please enter your name.');
        }
        await auth.signUp(
          email: email.text.trim(),
          password: password.text,
          emailRedirectTo: 'io.supabase.pixelmagic://login-callback/',
          data: {'full_name': name.text.trim(), 'mobile_number': normalizedPhone},
        );
        if (mounted) setState(() => notice = 'Registration complete. Please verify your email using the link sent to your Gmail/email inbox.');
      } else if (usePhone) {
        if (normalizedPhone.isEmpty) {
          throw const AuthException('Please enter a valid 10-digit Indian mobile number.');
        }
        final response = await Supabase.instance.client.functions.invoke(
          'phone-password-login',
          body: {'phone': normalizedPhone, 'password': password.text},
        );
        if (response.status != 200 || response.data is! Map || response.data['refresh_token'] == null) {
          throw const AuthException('Mobile number or password is incorrect.');
        }
        await auth.setSession(response.data['refresh_token'] as String);
      } else {
        if (email.text.trim().isEmpty) {
          throw const AuthException('Please enter your email address.');
        }
        await auth.signInWithPassword(email: email.text.trim(), password: password.text);
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() => error = e.code == '23505'
            ? 'This mobile number is already registered with another account. Please use a different number.'
            : 'Could not complete this step. Check your details and try again.');
      }
    } on AuthException catch (e) {
      final authMessage = e.message.toLowerCase();
      final duplicateMobile = authMessage.contains('profiles_mobile_number_unique') ||
          authMessage.contains('duplicate key') ||
          authMessage.contains('already exists') ||
          authMessage.contains('database error saving new user');
      if (mounted) {
        setState(() => error = duplicateMobile
            ? 'This mobile number may already be registered with another account. Please use a different number or contact support if the problem continues.'
            : e.message);
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Could not complete this step. Check your details and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> sendPasswordReset() async {
    FocusScope.of(context).unfocus();
    final address = email.text.trim();
    if (address.isEmpty || !address.contains('@')) {
      setState(() => error = 'Enter your registered email address first.');
      return;
    }
    setState(() { busy = true; error = null; notice = null; });
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(
        address,
        redirectTo: 'io.supabase.pixelmagic://login-callback/',
      );
      if (mounted) setState(() => notice = 'Password reset link sent. Open the email on this phone and follow the link to set a new password.');
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not send the reset link. Please try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> signInWithGoogle() async {
    setState(() { busy = true; error = null; notice = null; });
    try {
      await Supabase.instance.client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'io.supabase.pixelmagic://login-callback/',
      );
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Google sign-in is not configured yet. Please try email login.');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() { name.dispose(); email.dispose(); phone.dispose(); password.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PixelMagicLogo(size: 76),
        const SizedBox(height: 16),
        const Text('PixelMagic AI', textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Create something amazing', textAlign: TextAlign.center),
        const SizedBox(height: 28),
        if (creating) ...[
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Full name')),
          const SizedBox(height: 12),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email address')),
          const SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, maxLength: 10, decoration: const InputDecoration(labelText: 'Mobile number', prefixText: '+91 ', counterText: '')),
        ] else ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Email'), icon: Icon(Icons.email_outlined)),
              ButtonSegment(value: true, label: Text('Mobile'), icon: Icon(Icons.phone_android)),
            ],
            selected: {usePhone},
            onSelectionChanged: busy ? null : (value) => setState(() { usePhone = value.first; error = null; }),
          ),
          const SizedBox(height: 12),
          if (usePhone)
            TextField(controller: phone, keyboardType: TextInputType.phone, maxLength: 10, decoration: const InputDecoration(labelText: 'Mobile number', prefixText: '+91 ', counterText: ''))
          else
            TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email address')),
        ],
        const SizedBox(height: 12),
        TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
        if (notice != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(notice!, style: const TextStyle(color: Colors.greenAccent, fontSize: 12))),
        const SizedBox(height: 18),
        FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'Please wait…' : creating ? 'Register' : 'Login')),
        if (!creating && !usePhone)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy ? null : sendPasswordReset,
              child: const Text('Forgot password?'),
            ),
          ),
        if (!creating) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: busy ? null : signInWithGoogle,
            icon: const Icon(Icons.g_mobiledata, size: 28),
            label: const Text('Continue with Google'),
          ),
        ],
        TextButton(onPressed: busy ? null : () => setState(() { creating = !creating; error = null; notice = null; }), child: Text(creating ? 'Already registered? Login' : 'New here? Register')),
        if (creating)
          const Padding(padding: EdgeInsets.only(top: 8), child: Text('Register with your name, Gmail, mobile number and password. Verify your email from the link sent to your inbox. After verification, use either Gmail or mobile number with the same password.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white38, fontSize: 11))),
      ],
    )),
  )));
}

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({super.key});

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> savePassword() async {
    FocusScope.of(context).unfocus();
    if (password.text.length < 6) {
      setState(() => error = 'Password must be at least 6 characters.');
      return;
    }
    if (password.text != confirm.text) {
      setState(() => error = 'Both passwords do not match.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: password.text),
      );
      await Supabase.instance.client.auth.signOut();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password updated. Please log in with your new password.')),
        );
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not update your password. Please reopen the reset link and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() {
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Set a new password')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.lock_reset, size: 58, color: Color(0xFF55DCCB)),
              const SizedBox(height: 18),
              const Text('Create a new password', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 22),
              TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'New password')),
              const SizedBox(height: 12),
              TextField(controller: confirm, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password')),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
              const SizedBox(height: 18),
              FilledButton(onPressed: busy ? null : savePassword, child: Text(busy ? 'Please wait…' : 'Save new password')),
            ],
          ),
        ),
      ),
    ),
  );
}

class Feature {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool needsPhoto;
  const Feature(this.title, this.subtitle, this.icon, {this.needsPhoto = true});
}

const features = [
  Feature('AI Creative Studio', 'AI Image, AI Reels and Photo to Video in one place', Icons.auto_awesome, needsPhoto: false),
  Feature('Photo Editor', 'Advanced photo editing studio', Icons.tune, needsPhoto: false),
  Feature('Video Editor', 'Professional video production tools', Icons.movie, needsPhoto: false),
];

class CreativeHeroBanner extends StatelessWidget {
  const CreativeHeroBanner({super.key});

  @override
  Widget build(BuildContext context) => Container(
    height: 238,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(
        colors: [Color(0xFF101C35), Color(0xFF164B59), Color(0xFF27234D)],
        begin: Alignment.topLeft, end: Alignment.bottomRight,
      ),
      boxShadow: [BoxShadow(color: const Color(0xFF18C6B8).withOpacity(.16), blurRadius: 24, offset: const Offset(0, 10))],
    ),
    child: Stack(children: [
      Positioned(right: -38, top: -50, child: Container(width: 190, height: 190, decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF56E5D2).withOpacity(.10)))),
      Positioned(right: 8, bottom: -72, child: Container(width: 180, height: 180, decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFB48CFF).withOpacity(.13)))),
      Positioned(right: 20, top: 22, child: Transform.rotate(angle: .12, child: Container(
        width: 108, height: 146,
        decoration: BoxDecoration(color: const Color(0xFFFAE5C5), borderRadius: BorderRadius.circular(17), border: Border.all(color: Colors.white, width: 2), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, 8))]),
        child: ClipRRect(borderRadius: BorderRadius.circular(15), child: Stack(fit: StackFit.expand, children: [
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF79C6C4), Color(0xFFEF9D83), Color(0xFF533F69)]))),
          const Positioned(top: 14, left: 10, child: Icon(Icons.landscape_rounded, size: 68, color: Color(0xFF244E63))),
          Positioned(bottom: 10, left: 9, right: 9, child: Container(height: 22, decoration: BoxDecoration(color: Colors.white.withOpacity(.84), borderRadius: BorderRadius.circular(7)), child: const Center(child: Text('POSTER DESIGN', style: TextStyle(fontSize: 7, color: Color(0xFF26334B), fontWeight: FontWeight.w900, letterSpacing: 1))))),
        ])),
      ))),
      Positioned(right: 102, bottom: 28, child: Transform.rotate(angle: -.13, child: Container(
        width: 82, height: 112,
        decoration: BoxDecoration(color: const Color(0xFF211E38), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFF8EEADD), width: 1.5), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 12, offset: Offset(0, 6))]),
        child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.movie_creation_rounded, size: 30, color: Color(0xFFFFD479)),
          SizedBox(height: 4),
          Text('REELS', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 2)),
          SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.play_circle_fill_rounded, size: 16, color: Color(0xFF55DCCB)), Icon(Icons.auto_awesome, size: 16, color: Color(0xFFFFD479))]),
          SizedBox(height: 3),
          Text('EDIT', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: Colors.white70)),
        ]),
      ))),
      Positioned(left: 18, top: 19, right: 185, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFF55DCCB).withOpacity(.15), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF55DCCB).withOpacity(.45))), child: const Text('PIXELMAGIC CREATIVE STUDIO', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 8, letterSpacing: .8, fontWeight: FontWeight.w800, color: Color(0xFF9AF2E5)))),
        const SizedBox(height: 13),
        const Text('Make your ideas\nlook magical.', style: TextStyle(fontSize: 25, height: 1.12, fontWeight: FontWeight.w900, color: Colors.white)),
        const SizedBox(height: 8),
        const Text('PHOTO  •  VIDEO  •  AI ART', style: TextStyle(fontSize: 9, letterSpacing: 1.1, fontWeight: FontWeight.w800, color: Color(0xFFFFD479))),
        const SizedBox(height: 7),
        const Text('Edit photos, create videos and bring every idea to life.', maxLines: 3, style: TextStyle(fontSize: 10, height: 1.35, color: Colors.white70)),
      ])),
      Positioned(left: 18, bottom: 14, child: Row(children: const [
        Icon(Icons.auto_awesome, size: 13, color: Color(0xFFFFD479)),
        SizedBox(width: 5),
        Text('CREATE  •  EDIT  •  INSPIRE', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: Colors.white70)),
      ])),
    ]),
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? mobileNumber;
  bool checkingMobile = true;
  int selectedTab = 0;

  @override
  void initState() {
    super.initState();
    loadMobile();
  }

  Future<void> loadMobile() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      if (mounted) setState(() => checkingMobile = false);
      return;
    }
    try {
      final row = await Supabase.instance.client.from('profiles')
          .select('mobile_number').eq('id', user.id).maybeSingle();
      if (mounted) {
        setState(() {
          mobileNumber = row?['mobile_number'] as String?;
          checkingMobile = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => checkingMobile = false);
    }
  }

  Future<void> addMobile() async {
    final entered = await showDialog<String>(
      context: context,
      builder: (_) => const AddMobileDialog(),
    );
    final digits = (entered ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length != 10) {
      if (entered != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a valid 10-digit mobile number.')),
        );
      }
      return;
    }
    final normalized = '+91$digits';
    try {
      final user = Supabase.instance.client.auth.currentUser!;
      await Supabase.instance.client.from('profiles').upsert({
        'id': user.id,
        'mobile_number': normalized,
        'email': user.email,
        'display_name': user.userMetadata?['full_name'] ?? user.userMetadata?['name'],
      });
      if (mounted) setState(() => mobileNumber = normalized);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Mobile number saved.')),
        );
      }
    } on PostgrestException catch (e) {
      final message = e.code == '23505'
          ? 'This mobile number is already registered with another account. Please use a different number.'
          : 'Could not save this mobile number. Please try again.';
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save this mobile number. Please try again.')),
        );
      }
    }
  }

  Widget _homeContent() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
    children: [
      const CreativeHeroBanner(),
      const SizedBox(height: 22),
      const CreditsPanel(),
      const SizedBox(height: 24),
      const Text('Creative tools', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      _utilityBar(context, 'PixelMagic AI Chat Assistant', 'Chat with PixelMagic AI in Hindi or English', Icons.chat_bubble_outline,
        () => const GeminiChatScreen()),
      const SizedBox(height: 8),
      _utilityBar(context, 'AI Creative Studio', 'Cloudflare image generation, AI reels, photo animation and video editing', Icons.auto_awesome,
        () => const PixelMagicAiStudio()),
      const SizedBox(height: 8),
      _utilityBar(context, 'Background Remover', 'Remove photo background', Icons.layers_clear,
        () => const BackgroundRemoverScreen()),
      const SizedBox(height: 8),
      _utilityBar(context, 'Photo & Video Compressor', 'Reduce MB size of photos and videos', Icons.compress,
        () => const MediaCompressorScreen()),
      const SizedBox(height: 18),
      const Text('More creative tools', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFFFFD479))),
      const SizedBox(height: 8),
      _toolUtilityBar(context, 'Photo Editor', 'Advanced photo editing studio', Icons.tune,
        () => const ProPhotoEditorScreen()),
      const SizedBox(height: 8),
      _toolUtilityBar(context, 'Video Editor', 'Professional video production tools', Icons.movie,
        () => const ProVideoEditorScreen()),
      const SizedBox(height: 8),
      _toolUtilityBar(context, 'PDF Editor & Photo to PDF', 'Create PDFs, add / replace text, images and manage pages', Icons.picture_as_pdf,
        () => const ProPdfEditorScreen()),
      const SizedBox(height: 8),
      _toolUtilityBar(context, 'Logo & YouTube Design Studio', 'Logos, thumbnails, channel profile and banners', Icons.design_services,
        () => const LogoWallpaperStudio()),
      const SizedBox(height: 8),
      _toolUtilityBar(context, 'Wallpaper & Banner Templates', 'Festivals, scenery, famous places and campaign designs', Icons.wallpaper,
        () => const LogoWallpaperStudio()),
    ],
  );


  Widget _utilityBar(BuildContext context, String title, String subtitle, IconData icon, Widget Function() page) =>
    Material(
      color: const Color(0xFF111F2B),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page())),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(children: [
            Icon(icon, color: const Color(0xFF55DCCB), size: 23),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ])),
            const Icon(Icons.chevron_right, color: Colors.white54, size: 20),
          ]),
        ),
      ),
    );

  Widget _toolUtilityBar(BuildContext context, String title, String subtitle, IconData icon, Widget Function() page) =>
    Material(
      color: const Color(0xFF171A2A),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page())), 
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(children: [
            Icon(icon, color: const Color(0xFF55DCCB), size: 23),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)), 
              Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ])),
            const Icon(Icons.chevron_right, color: Colors.white54, size: 20),
          ]),
        ),
      ),
    );

  Future<void> _editDisplayName() async {
    final controller = TextEditingController(
      text: (Supabase.instance.client.auth.currentUser?.userMetadata?['full_name'] ??
          Supabase.instance.client.auth.currentUser?.userMetadata?['name'] ?? '').toString(),
    );
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Set your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Your name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty) return;
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser!;
      await client.auth.updateUser(UserAttributes(data: {
        ...?user.userMetadata,
        'full_name': value.trim(),
      }));
      await client.from('profiles').upsert({
        'id': user.id,
        'email': user.email,
        'display_name': value.trim(),
      });
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Name updated successfully.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update your name. Please try again.')),
        );
      }
    }
  }

  Widget _settingsContent() {
    final user = Supabase.instance.client.auth.currentUser;
    final displayName = (user?.userMetadata?['full_name'] ??
        user?.userMetadata?['name'] ?? 'PixelMagic user').toString();
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text('Account & Settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('Your profile, AI coins and ad rewards in one place.',
            style: TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 18),
        Card(
          color: const Color(0xFF111F2B),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset('assets/pixelmagic_logo.jpg',
                      width: 50, height: 50, fit: BoxFit.cover),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(displayName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  Text(user?.email ?? 'Email not available',
                      style: const TextStyle(color: Colors.white60, fontSize: 12)),
                ])),
                IconButton(onPressed: _editDisplayName, icon: const Icon(Icons.edit, color: Color(0xFF55DCCB)),
                    tooltip: 'Edit name'),
              ]),
              const Divider(height: 24),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.phone_android, color: Color(0xFF55DCCB)),
                title: const Text('Mobile number'),
                subtitle: Text(checkingMobile ? 'Loading…' : (mobileNumber ?? 'Not added yet')),
                trailing: mobileNumber == null
                    ? TextButton(onPressed: checkingMobile ? null : addMobile, child: const Text('Add once'))
                    : const Icon(Icons.verified, color: Colors.greenAccent),
              ),
              const Text('Your mobile number can be added once and cannot be changed later.',
                  style: TextStyle(color: Colors.white38, fontSize: 10)),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        const CreditsPanel(),
        const SizedBox(height: 14),
        const AdCoinsPanel(),
        const SizedBox(height: 14),
        Card(
          color: const Color(0xFF111F2B),
          child: ListTile(
            leading: const Icon(Icons.lock_reset, color: Color(0xFF55DCCB)),
            title: const Text('Change password'),
            subtitle: const Text('Update your account password securely'),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const PasswordChangeDialog(),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          color: const Color(0xFF24191E),
          child: ListTile(
            leading: const Icon(Icons.logout, color: Colors.redAccent),
            title: const Text('Log out'),
            subtitle: const Text('Sign out from this PixelMagic AI account'),
            onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Log out?'),
                  content: const Text('Are you sure you want to sign out?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Log out')),
                  ],
                ),
              );
              if (confirm == true) await Supabase.instance.client.auth.signOut();
            },
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget _downloadsContent() => const LocalDownloadsScreen();

  @override
  Widget build(BuildContext context) {
    final titles = ['PixelMagic AI', 'Downloads', 'Account & Settings'];
    final pages = [_homeContent(), _downloadsContent(), _settingsContent()];
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          const PixelMagicLogo(size: 34),
          const SizedBox(width: 9),
          Text(titles[selectedTab], style: const TextStyle(fontWeight: FontWeight.bold)),
        ]),
      ),
      body: SafeArea(child: IndexedStack(index: selectedTab, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedTab,
        onDestinationSelected: (index) => setState(() => selectedTab = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.download_outlined), selectedIcon: Icon(Icons.download), label: 'Downloads'),
          NavigationDestination(icon: Icon(Icons.manage_accounts_outlined), selectedIcon: Icon(Icons.manage_accounts), label: 'Account'),
        ],
      ),
    );
  }
}

class AddMobileDialog extends StatefulWidget {
  const AddMobileDialog({super.key});

  @override
  State<AddMobileDialog> createState() => _AddMobileDialogState();
}

class _AddMobileDialogState extends State<AddMobileDialog> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add mobile number'),
    content: TextField(
      controller: controller,
      keyboardType: TextInputType.phone,
      maxLength: 10,
      decoration: const InputDecoration(
        labelText: '10-digit mobile number',
        prefixText: '+91 ',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text),
        child: const Text('Save'),
      ),
    ],
  );
}

class FeatureScreen extends StatefulWidget {
  final Feature feature;
  const FeatureScreen({super.key, required this.feature});
  @override
  State<FeatureScreen> createState() => _FeatureScreenState();
}

class _FeatureScreenState extends State<FeatureScreen> {
  final picker = ImagePicker();
  final prompt = TextEditingController();
  XFile? selectedImage;
  bool picking = false;

  Future<void> chooseImage() async {
    setState(() => picking = true);
    try {
      final image = await picker.pickImage(source: ImageSource.gallery, imageQuality: 92);
      if (image != null && mounted) setState(() => selectedImage = image);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the photo gallery. Please try again.')));
    }
    if (mounted) setState(() => picking = false);
  }

  @override
  void dispose() { prompt.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final needsPhoto = widget.feature.needsPhoto;
    return Scaffold(
      appBar: AppBar(title: Text(widget.feature.title)),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(widget.feature.subtitle, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 18),
        if (needsPhoto) InkWell(
          onTap: picking ? null : chooseImage,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            height: 270, width: double.infinity,
            decoration: BoxDecoration(color: const Color(0xFF111F2B), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF286A68))),
            clipBehavior: Clip.antiAlias,
            child: selectedImage == null
              ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.add_photo_alternate_outlined, size: 54, color: Color(0xFF55DCCB)), const SizedBox(height: 12), Text(picking ? 'Opening gallery…' : 'Tap to choose a photo'), const SizedBox(height: 5), const Text('Select an image from your phone', style: TextStyle(color: Colors.white54, fontSize: 12))])
              : Image.file(File(selectedImage!.path), fit: BoxFit.contain),
          ),
        ),
        if (selectedImage != null) Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [const Icon(Icons.check_circle, color: Colors.greenAccent, size: 17), const SizedBox(width: 7), const Expanded(child: Text('Photo selected on this device', style: TextStyle(color: Colors.white70, fontSize: 12))), TextButton(onPressed: chooseImage, child: const Text('Change'))]),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: prompt, minLines: 3, maxLines: 5,
          decoration: InputDecoration(
            labelText: widget.feature.title == 'AI Photo' || widget.feature.title == 'AI Reels' ? 'Describe your idea' : 'What would you like to change?',
            hintText: 'Write your creative idea here…', alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: null,
          icon: const Icon(Icons.cloud_off),
          label: const Text('This tool is not connected yet'),
        ),
        const SizedBox(height: 12),
        const Text('This feature is not connected to an AI generation service yet. The photo and prompt controls are only a preview.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 11)),
      ]),
    );
  }
}


class PasswordChangeDialog extends StatefulWidget {
  const PasswordChangeDialog({super.key});

  @override
  State<PasswordChangeDialog> createState() => _PasswordChangeDialogState();
}

class _PasswordChangeDialogState extends State<PasswordChangeDialog> {
  final current = TextEditingController();
  final next = TextEditingController();
  final confirm = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> save() async {
    if (next.text.length < 6 || next.text != confirm.text) {
      setState(() => error = next.text.length < 6
          ? 'New password must be at least 6 characters.'
          : 'New passwords do not match.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: next.text, currentPassword: current.text),
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password changed successfully.')),
      );
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not change password. Check your current password and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() {
    current.dispose(); next.dispose(); confirm.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change password'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: current, obscureText: true,
          decoration: const InputDecoration(labelText: 'Current password')),
      const SizedBox(height: 10),
      TextField(controller: next, obscureText: true,
          decoration: const InputDecoration(labelText: 'New password')),
      const SizedBox(height: 10),
      TextField(controller: confirm, obscureText: true,
          decoration: const InputDecoration(labelText: 'Confirm new password')),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 10),
          child: Text(error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
    ])),
    actions: [
      TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Saving…' : 'Update')),
    ],
  );
}

class AdCoinsPanel extends StatefulWidget {
  const AdCoinsPanel({super.key});
  @override
  State<AdCoinsPanel> createState() => _AdCoinsPanelState();
}
class _AdCoinsPanelState extends State<AdCoinsPanel> {
  static const String _testRewardedAdUnit = String.fromEnvironment(
    'ADMOB_REWARDED_AD_UNIT_ID',
    defaultValue: 'ca-app-pub-3940256099942544/5224354917',
  );
  RewardedAd? _ad;
  bool _loading = false, _showing = false, _converting = false;
  int _adCoins = 0, _videoCoins = 0;
  String? _error;

  @override
  void initState() { super.initState(); _refresh(); _loadAd(); }
  @override
  void dispose() { _ad?.dispose(); super.dispose(); }

  Future<void> _refresh() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;
    try {
      final rows = await Future.wait([
        Supabase.instance.client.from('ad_coin_wallets').select('balance').eq('user_id', user.id).maybeSingle(),
        Supabase.instance.client.from('user_video_credits').select('balance').eq('user_id', user.id).maybeSingle(),
      ]);
      if (!mounted) return;
      setState(() {
        _adCoins = (rows[0]?['balance'] as num?)?.toInt() ?? 0;
        _videoCoins = (rows[1]?['balance'] as num?)?.toInt() ?? 0;
      });
    } catch (_) { if (mounted) setState(() => _error = 'Could not load coin balances.'); }
  }

  void _loadAd() {
    if (_loading || _ad != null) return;
    _loading = true;
    RewardedAd.load(
      adUnitId: _testRewardedAdUnit,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _loading = false;
          if (!mounted) { ad.dispose(); return; }
          setState(() { _ad = ad; _error = null; });
        },
        onAdFailedToLoad: (error) {
          _loading = false;
          if (mounted) setState(() => _error = 'Ad unavailable right now. Please try again.');
        },
      ),
    );
  }

  Future<void> _grantTestAdCoin() async {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    try {
      await Supabase.instance.client.rpc('claim_ad_coin', params: {'p_transaction_id': id});
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('1 Ad Coin added for the completed test ad.')),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Ad completed, but the coin could not be credited. Please refresh.');
    }
  }

  void _watchAd() {
    final ad = _ad;
    if (ad == null || _showing) { _loadAd(); return; }
    setState(() { _showing = true; _ad = null; _error = null; });
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) { ad.dispose(); if (mounted) setState(() => _showing = false); _loadAd(); },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        if (mounted) {
          setState(() { _showing = false; _error = 'Ad could not be shown. Please try again.'; });
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ad could not be shown. No coin was awarded.')));
        }
        _loadAd();
      },
    );
    ad.show(onUserEarnedReward: (ad, reward) { _grantTestAdCoin(); });
  }

  Future<void> _convert() async {
    if (_adCoins < 100 || _converting) return;
    setState(() { _converting = true; _error = null; });
    try {
      final result = await Supabase.instance.client.rpc('convert_ad_coins_to_video_credits');
      await _refresh();
      final data = Map<String, dynamic>.from(result as Map);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('100 Ad Coins converted into 5 Video Coins. Remaining: ${data['ad_coins_balance']} Ad Coins; Video balance: ${data['video_coins_balance']}.'),
        ));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Conversion failed. You need at least 100 Ad Coins.');
    } finally { if (mounted) setState(() => _converting = false); }
  }

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFF111F2B),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.ondemand_video, color: Color(0xFFFFD479)),
          SizedBox(width: 8),
          Expanded(child: Text('Watch Ads & Earn Coins', style: TextStyle(fontWeight: FontWeight.bold))),
        ]),
        const SizedBox(height: 8),
        const Text('Watch one complete rewarded ad and earn 1 Ad Coin.', style: TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _coinTile('Ad Coins', _adCoins, Icons.play_circle_outline)),
          const SizedBox(width: 8),
          Expanded(child: _coinTile('Video Coins', _videoCoins, Icons.movie_creation_outlined)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(
          value: (_adCoins % 100) / 100, minHeight: 7, backgroundColor: Colors.white12, color: const Color(0xFF55DCCB),
        )),
        const SizedBox(height: 7),
        const Text('100 Ad Coins = 5 Video Coins', style: TextStyle(color: Color(0xFFFFD479), fontWeight: FontWeight.w700, fontSize: 12)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: _showing ? null : _ad == null ? _loadAd : _watchAd,
            icon: const Icon(Icons.play_arrow),
            label: Text(_showing ? 'Ad running…' : _ad == null ? (_loading ? 'Loading ad…' : 'Retry ad') : 'Watch ad · +1'),
          )),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(
            onPressed: _adCoins >= 100 && !_converting ? _convert : null,
            child: Text(_converting ? 'Converting…' : 'Convert 100 → 5'),
          )),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 11))),
        const SizedBox(height: 5),
        const Text('Only a completed rewarded ad earns a coin. Every 100 Ad Coins can be exchanged for 5 AI Video Coins.', style: TextStyle(color: Colors.white38, fontSize: 10)),
      ]),
    ),
  );

  Widget _coinTile(String label, int value, IconData icon) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(color: const Color(0xFF192A35), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF31535A))),
    child: Row(children: [
      Icon(icon, color: const Color(0xFF55DCCB), size: 19),
      const SizedBox(width: 7),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$value', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.white60)),
      ])),
    ]),
  );
}

class CreditsPanel extends StatelessWidget {
  const CreditsPanel({super.key});

  Future<int?> loadCredits() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return null;
    final row = await Supabase.instance.client
        .from('user_credits')
        .select('balance')
        .eq('user_id', user.id)
        .maybeSingle();
    return row == null ? 0 : (row['balance'] as num).toInt();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<int?>(
    future: loadCredits(),
    builder: (context, snapshot) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF111F2B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF254D50)),
      ),
      child: Row(children: [
        const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFFFFD479), size: 25),
        const SizedBox(width: 10),
        const Expanded(child: Text('AI Coin Wallet', style: TextStyle(fontWeight: FontWeight.w600))),
        Text(
          snapshot.hasError ? '—' : snapshot.hasData ? '${snapshot.data ?? 0}' : '…',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF55DCCB)),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () => showDialog<void>(context: context, builder: (_) => AlertDialog(
            title: const Text('Buy AI Coins'),
            content: const Text('Coin purchase packages and secure payment are not active yet. No payment will be taken until a payment provider and coin package prices are configured.'),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
          )),
          child: const Text('Buy Coins', style: TextStyle(fontSize: 11)),
        ),
      ]),
    ),
  );
}


