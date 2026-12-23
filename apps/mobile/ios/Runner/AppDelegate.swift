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
    // centros pelo ângulo mediano das linhas, agrupa em fileiras de cima para baixo e ordena cada fileira da
    // esquerda para a direita. Em pixels: as coordenadas do Vision são proporcionais a cada lado da foto.
    let sideways = [.left, .right, .leftMirrored, .rightMirrored].contains(orientation)
    let width = Double(sideways ? image.height : image.width)
    let height = Double(sideways ? image.width : image.height)
    func pixels(_ p: CGPoint) -> (x: Double, y: Double) { (Double(p.x) * width, Double(p.y) * height) }
    let observations = request.results ?? []
    if observations.isEmpty { return [String]() }
    let angles = observations.map { o -> Double in
      let (l, r) = (pixels(o.topLeft), pixels(o.topRight))
      return atan2(r.y - l.y, r.x - l.x)
    }.sorted()
    let angle = angles[angles.count / 2]
    let (c, s) = (cos(-angle), sin(-angle))
    let placed = observations.map { o -> (x: Double, y: Double, text: String) in
      let p = pixels(CGPoint(x: o.boundingBox.midX, y: o.boundingBox.midY))
      return (p.x * c - p.y * s, p.x * s + p.y * c, o.topCandidates(1).first?.string ?? "")
    }
    // Altura da linha medida nos cantos: a da caixa vira o comprimento do texto quando a etiqueta está girada.
    let heights = observations.map { o -> Double in
      let (t, b) = (pixels(o.topLeft), pixels(o.bottomLeft))
      return hypot(t.x - b.x, t.y - b.y)
    }.sorted()
    let tolerance = heights[heights.count / 2] * 0.5
    var rows: [[(x: Double, y: Double, text: String)]] = []
    for line in placed.sorted(by: { $0.y > $1.y }) {
      if let first = rows.last?.first, first.y - line.y <= tolerance {
        rows[rows.count - 1].append(line)
      } else {
        rows.append([line])
      }
    }
    return rows.flatMap { $0.sorted { $0.x < $1.x } }.map { $0.text }.filter { !$0.isEmpty }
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
