import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:provider/provider.dart';
import 'providers/favorites_provider.dart';
import 'providers/saved_addresses_provider.dart';
import 'providers/saved_routes_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/station_provider.dart';
import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileAds.instance.initialize();
  runApp(const GasFitApp());
}

class GasFitApp extends StatelessWidget {
  const GasFitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SettingsProvider()..load()),
        ChangeNotifierProvider(create: (_) => StationProvider()),
        ChangeNotifierProvider(create: (_) => FavoritesProvider()..load()),
        ChangeNotifierProvider(create: (_) => SavedRoutesProvider()..load()),
        ChangeNotifierProvider(create: (_) => SavedAddressesProvider()..load()),
      ],
      child: MaterialApp(
        title: '주유핏',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const HomeScreen(),
      ),
    );
  }
}
