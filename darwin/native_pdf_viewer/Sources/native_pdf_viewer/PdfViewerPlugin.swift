#if os(macOS)
  import FlutterMacOS
#else
  import Flutter
#endif

/// Lifecycle only. Dart talks to `PdfViewerApi` through the Objective-C runtime (ffigen + objective_c).
public class PdfViewerPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}
}
