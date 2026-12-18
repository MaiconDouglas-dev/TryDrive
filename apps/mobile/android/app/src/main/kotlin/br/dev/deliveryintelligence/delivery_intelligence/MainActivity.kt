package br.dev.deliveryintelligence.delivery_intelligence

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        LabelOcrChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }
}
