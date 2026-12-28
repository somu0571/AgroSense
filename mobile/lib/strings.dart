import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'l10n/generated/app_localizations.dart';

extension LocalText on BuildContext {
  AppLocalizations get l =>
      AppLocalizations.of(this) ?? lookupAppLocalizations(const Locale('en'));
  bool get hindi => l.localeName == 'hi';
  String tr(String english, String translation) =>
      hindi ? translation : english;
  String date(String? value, {bool time = false}) => value == null
      ? ''
      : DateFormat(
          time ? 'd MMM · h:mm a' : 'd MMM yyyy',
          l.localeName,
        ).format(DateTime.parse(value).toLocal());

  String crop(String name) => switch (name) {
    'Tomato' => l.tomato,
    'Potato' => l.potato,
    'Bell pepper' => l.bell,
    'Rice' => l.rice,
    'Wheat' => l.wheat,
    'Maize' => l.maize,
    'Beans' => l.beans,
    _ => name,
  };

  // Only translate server and client messages. Leave user-authored notes intact.
  String message(String value) => switch (value) {
    'Activity changed. Refresh and retry.' ||
    'Crop no longer available.' ||
    'Activity not found.' => l.conflict,
    'Invalid model response.' => l.uncalibrated,
    'Scan not found.' || 'Image unavailable.' => l.noImage,
    'Market prices unavailable.' => l.priceDown,
    'Maps unavailable.' => l.mapDown,
    'Invalid upload or file too large.' => l.fileLimit,
    'Saving changes. Please wait.' => l.waitSave,
    'Enter a valid email address.' => l.invalidEmail,
    'Use at least 8 characters for your password.' => l.shortPassword,
    'If your account exists, a code is on its way.' => l.codeSent,
    'Password updated. Sign in with your new password.' => l.passwordUpdated,
    'Enter a positive farm size in acres.' => l.badAcres,
    'Enter a positive size in acres.' => l.badSize,
    'Enter a farm name.' => l.requireFarm,
    'Enter a crop name.' => l.requireCrop,
    'Enter an activity.' => l.requireActivity,
    'Choose a future time.' => l.futureTime,
    'Cannot open reference.' => l.referenceError,
    'Choose an image under 6 MB.' => l.largeFile,
    'Select a server before signing in.' => l.selectServer,
    'Image upload failed. Please try again.' => tr(
      'Could not upload your photos. Please try again.',
      'फ़ोटो अपलोड नहीं हुईं। फिर कोशिश करें।',
    ),
    'Request failed' => l.requestError,
    'Unexpected server response.' => l.serverError,
    'Connection timed out. Try again.' => l.timeout,
    'Cannot reach AgroSense. Check your connection.' => l.connection,
    'Local storage unavailable. Restart the app to try again.' =>
      l.localStorage,
    'Configure a Google web client ID to sign in with Google.' =>
      l.googleConfig,
    'Session expired. Sign in to continue.' => l.expired,
    'A queued note belongs to a deleted farm.' => l.deletedNote,
    'Your session changed.' => l.changed,
    'Unable to complete that action. Try again.' => l.generic,
    'Please sign in again.' => l.signInAgain,
    'Session expired. Sign in again.' => l.session,
    'Account unavailable.' => l.noAccount,
    'Incorrect email or password.' => l.incorrect,
    'Verify your Google account first.' => l.verifyGoogle,
    'Please use your existing password to sign in.' => l.existingPassword,
    'Email recovery is not configured.' => l.noMail,
    'Invalid or expired reset code.' => l.invalidCode,
    'Farm not found.' => l.missingFarm,
    'Crop not found.' => l.missingCrop,
    'Crop limit reached.' => l.cropLimit,
    'Choose a JPEG, PNG or WebP image.' => l.photoType,
    'Choose a valid JPEG, PNG or WebP leaf photo.' => l.badImage,
    'Invalid upload. Select one photo up to 6 MB.' => l.badUpload,
    'Check your input and try again.' => l.invalidInput,
    'This entry already exists.' => l.duplicate,
    'Something went wrong. Please try again.' => l.serverFailure,
    'Too many requests. Try again later.' => l.tooMany,
    'Origin not allowed.' => l.origin,
    'Upstream service unavailable. Please try again.' => l.unavailable,
    'Image storage unavailable.' => l.noStorage,
    'Invalid server address.' => l.invalidServer,
    'Google sign-in is not configured.' => l.googleSetup,
    'Google sign-in canceled.' => l.googleCanceled,
    'Google sign-in interrupted.' => l.googleTryAgain,
    'Invalid Google sign-in.' => l.invalidGoogle,
    'The farm assistant needs a Gemini API key on the server.' => l.noGemini,
    'Weather needs OPENWEATHER_API_KEY on the server.' => l.noWeather,
    'No answer available. Try rephrasing your question.' => l.noAnswer,
    'Gemini model unavailable. Check GEMINI_MODEL.' => l.noModel,
    'Location not found. Check the city or coordinates.' => l.badPlace,
    'Add a city or coordinates to your farm.' => l.needPlace,
    'Use latitude, longitude within valid ranges.' => l.badCoords,
    'High chance of rain' => l.rainAlert,
    'Strong winds forecast' => l.windAlert,
    'Possible frost' => l.frostAlert,
    'High temperatures forecast' => l.heatAlert,
    'Thunderstorm forecast' => l.stormAlert,
    'Leaf scan ready' => l.noticeScan,
    'Open the result and check the symptoms before acting.' => l.noticeScanBody,
    'Welcome to AgroSense' => l.noticeWelcome,
    'Start with a clear photo of one tomato, potato or bell pepper leaf.' =>
      l.noticeWelcomeBody,
    'Farm reminder' => l.noticeReminder,
    'Forecast' => l.forecastWord,
    'OpenWeather request limit reached. Try again later.' => l.limitOpenWeather,
    'OpenWeather rejected the server key. Check credentials and API access.' =>
      l.keyOpenWeather,
    'OpenWeather is unavailable. Try again later.' => l.downOpenWeather,
    'OpenWeather returned incomplete data.' => l.dataOpenWeather,
    'OpenWeather timed out. Please retry.' => l.timeoutOpenWeather,
    'Gemini request limit reached. Try again later.' => l.limitGemini,
    'Gemini rejected the server key. Check credentials and API access.' =>
      l.keyGemini,
    'Gemini is unavailable. Try again later.' => l.downGemini,
    'Gemini returned incomplete data.' => l.dataGemini,
    'Gemini timed out. Please retry.' => l.timeoutGemini,
    _ => value.replaceAll(
      RegExp('gemini(?:_model)?', caseSensitive: false),
      'AgroSense AI Assistant',
    ),
  };

  String noticeTitle(Map<String, dynamic> notice) {
    final String title = notice['title'];
    if (notice['kind'] == 'weather') {
      return title.replaceFirst(RegExp(r'Forecast$'), l.forecastWord);
    }
    return message(title);
  }

  String noticeBody(Map<String, dynamic> notice) {
    final String body = notice['body'];
    return switch (notice['kind']) {
      'reminder' => body,
      'weather' => body.split('. ').map(message).join(' · '),
      _ => message(body),
    };
  }
}
