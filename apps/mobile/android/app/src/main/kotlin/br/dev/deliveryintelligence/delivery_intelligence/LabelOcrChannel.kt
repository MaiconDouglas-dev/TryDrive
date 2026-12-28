package br.dev.deliveryintelligence.delivery_intelligence

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Leitura de etiqueta no aparelho (ciclo 3.2.2). ML Kit com o modelo latino embutido no app
 * (`com.google.mlkit:text-recognition`): funciona sem conexão desde o primeiro uso, sem download pelo Play Services.
 * A imagem e o texto não saem do aparelho; nada é registrado em log.
 */
class LabelOcrChannel(private val context: Context, messenger: BinaryMessenger) {
    /** Criado na primeira leitura e fechado ao sair da tela: os modelos ocupam memória enquanto ele existir. */
    private var recognizer: TextRecognizer? = null

    /**
     * Ordem de leitura pela direção do próprio texto: a etiqueta pode estar girada na foto. O ângulo e a altura vêm da
     * mediana das linhas; o agrupamento em fileiras está em [ReadingOrder].
     */
    private fun readingOrder(lines: List<com.google.mlkit.vision.text.Text.Line>): List<String> {
        val placed = lines.mapNotNull { line ->
            val p = line.cornerPoints ?: return@mapNotNull null
            if (p.size < 4) return@mapNotNull null
            val angle = Math.atan2((p[1].y - p[0].y).toDouble(), (p[1].x - p[0].x).toDouble())
            val cx = p.sumOf { it.x.toDouble() } / p.size
            val cy = p.sumOf { it.y.toDouble() } / p.size
            val h = Math.hypot((p[3].x - p[0].x).toDouble(), (p[3].y - p[0].y).toDouble())
            arrayOf(angle, cx, cy, h) to line.text
        }
        if (placed.isEmpty()) return lines.map { it.text }
        val angle = placed.map { it.first[0] }.sorted()[placed.size / 2]
        val tolerance = placed.map { it.first[3] }.sorted()[placed.size / 2] * 0.5
        return ReadingOrder.sort(placed.map { (v, text) -> PlacedLine(v[1], v[2], text) }, angle, tolerance)
    }

    init {
        MethodChannel(messenger, "trydrive/label_ocr").setMethodCallHandler { call, result ->
            when (call.method) {
                "recognize" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("BAD_ARGS", null, null)
                        return@setMethodCallHandler
                    }
                    val image = try {
                        InputImage.fromFilePath(context, Uri.fromFile(File(path)))
                    } catch (e: Exception) {
                        result.error("IMAGE_UNREADABLE", null, null)
                        return@setMethodCallHandler
                    }
                    val reader = recognizer
                        ?: TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS).also { recognizer = it }
                    reader.process(image)
                        .addOnSuccessListener { text ->
                            val lines = try {
                                readingOrder(text.textBlocks.flatMap { it.lines })
                            } catch (e: RuntimeException) {
                                // Uma exceção aqui derrubaria o app: vira falha de leitura, com nova tentativa.
                                result.error("OCR_FAILED", null, null)
                                return@addOnSuccessListener
                            }
                            result.success(lines)
                        }
                        .addOnFailureListener { result.error("OCR_FAILED", null, null) }
                }
                "release" -> {
                    recognizer?.close()
                    recognizer = null
                    result.success(null)
                }
                // Fotos que o plugin de câmera deixou no cache (ex.: app fechado no meio da leitura).
                "purgeCaptures" -> {
                    val removed = context.cacheDir.listFiles { f -> f.isFile && f.name.startsWith("CAP") && f.name.endsWith(".jpg") }
                        ?.count { it.delete() } ?: 0
                    result.success(removed)
                }
                "openSettings" -> {
                    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(intent)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
