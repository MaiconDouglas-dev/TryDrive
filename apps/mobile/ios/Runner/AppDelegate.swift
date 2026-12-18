import Flutter
import ImageIO
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LabelOcr") {
      LabelOcr.register(messenger: registrar.messenger())
    }
  }
}

/// Leitura de etiqueta no aparelho (ciclo 3.2.2) com o Vision da Apple: português (pt-BR), nível preciso, sem
/// download de modelo. A imagem e o texto não saem do aparelho; nada é registrado em log.
enum LabelOcr {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "trydrive/label_ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "recognize":
        guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
          result(FlutterError(code: "BAD_ARGS", message: nil, details: nil))
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let outcome = recognize(path: path)
          DispatchQueue.main.async { result(outcome) }
        }
      case "purgeCaptures":
        result(purgeCaptures())
      case "openSettings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func recognize(path: String) -> Any {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
      return FlutterError(code: "IMAGE_UNREADABLE", message: nil, details: nil)
    }
    // A foto da câmera vem com a orientação no EXIF; o Vision precisa dela para ler na direção certa.
    var orientation = CGImagePropertyOrientation.up
    if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let raw = props[kCGImagePropertyOrientation] as? UInt32,
      let value = CGImagePropertyOrientation(rawValue: raw)
    {
      orientation = value
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["pt-BR"]
    // Sem correção de idioma: ela pode "corrigir" números, CEP e siglas de UF.
    request.usesLanguageCorrection = false
    do {
      try VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:]).perform([request])
    } catch {
      return FlutterError(code: "OCR_FAILED", message: nil, details: nil)
    }
    // Ordem de leitura pela direção do próprio texto: a etiqueta pode estar girada na foto (90°, 180°…). Gira os
    // centros pelo ângulo mediano das linhas e ordena de cima para baixo, depois da esquerda para a direita.
    let observations = request.results ?? []
    let angles = observations.map { o -> Double in
      Double(atan2(o.topRight.y - o.topLeft.y, o.topRight.x - o.topLeft.x))
    }.sorted()
    let angle = angles.isEmpty ? 0 : angles[angles.count / 2]
    let (c, s) = (cos(-angle), sin(-angle))
    let placed = observations.map { o -> (Double, Double, String) in
      let x = Double(o.boundingBox.midX)
      let y = Double(o.boundingBox.midY)
      return (x * c - y * s, x * s + y * c, o.topCandidates(1).first?.string ?? "")
    }
    let height = observations.map { Double($0.boundingBox.height) }.sorted()
    let tolerance = (height.isEmpty ? 0.02 : height[height.count / 2]) * 0.5
    let lines = placed
      .sorted { a, b in abs(a.1 - b.1) > tolerance ? a.1 > b.1 : a.0 < b.0 }
      .map { $0.2 }
      .filter { !$0.isEmpty }
    return lines
  }

  /// Fotos que o plugin de câmera deixou em tmp/camera/pictures (ex.: app fechado no meio da leitura).
  private static func purgeCaptures() -> Int {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("camera/pictures")
    let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    var removed = 0
    for file in files where file.lastPathComponent.hasPrefix("CAP_") {
      if (try? FileManager.default.removeItem(at: file)) != nil { removed += 1 }
    }
    return removed
  }
}
