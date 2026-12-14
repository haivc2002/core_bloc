import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'core_localizations_en.dart';
import 'core_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of GlobalCoreLocalizations
/// returned by `GlobalCoreLocalizations.of(context)`.
///
/// Applications need to include `GlobalCoreLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/core_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: GlobalCoreLocalizations.localizationsDelegates,
///   supportedLocales: GlobalCoreLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the GlobalCoreLocalizations.supportedLocales
/// property.
abstract class GlobalCoreLocalizations {
  GlobalCoreLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static GlobalCoreLocalizations? of(BuildContext context) {
    return Localizations.of<GlobalCoreLocalizations>(
      context,
      GlobalCoreLocalizations,
    );
  }

  static const LocalizationsDelegate<GlobalCoreLocalizations> delegate =
      _GlobalCoreLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('vi'),
  ];

  /// No description provided for @unknownError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong!'**
  String get unknownError;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @success.
  ///
  /// In en, this message translates to:
  /// **'Success'**
  String get success;

  /// No description provided for @failure.
  ///
  /// In en, this message translates to:
  /// **'Failure'**
  String get failure;

  /// No description provided for @waiting.
  ///
  /// In en, this message translates to:
  /// **'Please wait'**
  String get waiting;

  /// No description provided for @notification.
  ///
  /// In en, this message translates to:
  /// **'Notification'**
  String get notification;

  /// No description provided for @serverError.
  ///
  /// In en, this message translates to:
  /// **'A server error occurred'**
  String get serverError;

  /// No description provided for @serverBusy.
  ///
  /// In en, this message translates to:
  /// **'The system is busy'**
  String get serverBusy;

  /// No description provided for @noServerResponse.
  ///
  /// In en, this message translates to:
  /// **'No response received from the server'**
  String get noServerResponse;

  /// No description provided for @networkTimeout.
  ///
  /// In en, this message translates to:
  /// **'Connection to the server timed out'**
  String get networkTimeout;

  /// No description provided for @networkDisconnected.
  ///
  /// In en, this message translates to:
  /// **'No network connection, please check again!'**
  String get networkDisconnected;
}

class _GlobalCoreLocalizationsDelegate
    extends LocalizationsDelegate<GlobalCoreLocalizations> {
  const _GlobalCoreLocalizationsDelegate();

  @override
  Future<GlobalCoreLocalizations> load(Locale locale) {
    return SynchronousFuture<GlobalCoreLocalizations>(
      lookupGlobalCoreLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_GlobalCoreLocalizationsDelegate old) => false;
}

GlobalCoreLocalizations lookupGlobalCoreLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return GlobalCoreLocalizationsEn();
    case 'vi':
      return GlobalCoreLocalizationsVi();
  }

  throw FlutterError(
    'GlobalCoreLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
