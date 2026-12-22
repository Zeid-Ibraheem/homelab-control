// Version de l'application. Elle n'est écrite que dans pubspec.yaml : GitHub la
// transmet à la construction (--dart-define=APP_VERSION).
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'construite à la main');
