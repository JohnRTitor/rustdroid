/// The state of the language server of an editor session.
///
/// The native layer reports it as a string; this enum is the only form the
/// app compares against, so a typo cannot silently disable a check.
enum LspStatus {
  /// No server runs.
  stopped('stopped'),

  /// The server is starting or initialising.
  starting('starting'),

  /// The server answers requests.
  ready('ready'),

  /// The server failed or died.
  crashed('crashed'),

  /// A status the native layer reported that this app does not know.
  ///
  /// It is treated like a stopped server: nothing claims it is ready.
  unknown('unknown');

  const LspStatus(this.nativeValue);

  /// The value the Rust core uses for the status.
  final String nativeValue;

  /// Parses the status string the Rust core reports.
  static LspStatus fromNative(String value) {
    final normalized = value.trim().toLowerCase();
    for (final status in values) {
      if (status.nativeValue == normalized) return status;
    }
    return unknown;
  }

  /// Whether the server is ready to answer requests.
  bool get isReady => this == ready;

  /// Whether the server failed.
  bool get isCrashed => this == crashed;

  /// Whether a server runs or is starting.
  bool get isActive => this == starting || this == ready;
}
