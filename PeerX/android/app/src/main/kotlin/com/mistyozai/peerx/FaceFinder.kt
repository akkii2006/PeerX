package com.mistyozai.peerx

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Finds faces for PeerZ face lenses, on the phone. Answers 0..1 points in the
/// upright picture.
object FaceFinder {
    private val detector by lazy {
        FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                .setMinFaceSize(0.12f)
                .build()
        )
    }

    private fun answer(faces: List<Face>, w: Float, h: Float): List<Map<String, Any?>> = faces.map { f ->
        fun lm(t: Int): List<Double>? = f.getLandmark(t)?.position?.let { listOf((it.x / w).toDouble(), (it.y / h).toDouble()) }
        mapOf(
            "box" to listOf(f.boundingBox.left / w.toDouble(), f.boundingBox.top / h.toDouble(), f.boundingBox.right / w.toDouble(), f.boundingBox.bottom / h.toDouble()),
            "le" to lm(FaceLandmark.LEFT_EYE),
            "re" to lm(FaceLandmark.RIGHT_EYE),
            "nose" to lm(FaceLandmark.NOSE_BASE),
            "mouth" to lm(FaceLandmark.MOUTH_BOTTOM),
        )
    }

    fun file(context: Context, path: String, result: MethodChannel.Result) {
        try {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, opts)
            val w = opts.outWidth.toFloat()
            val h = opts.outHeight.toFloat()
            val img = InputImage.fromFilePath(context, Uri.fromFile(File(path)))
            detector.process(img)
                .addOnSuccessListener { result.success(answer(it, w, h)) }
                .addOnFailureListener { result.success(emptyList<Any>()) }
        } catch (_: Exception) {
            result.success(emptyList<Any>())
        }
    }

    fun frame(bytes: ByteArray, width: Int, height: Int, rotation: Int, result: MethodChannel.Result) {
        try {
            val img = InputImage.fromByteArray(bytes, width, height, rotation, InputImage.IMAGE_FORMAT_NV21)
            val sideways = rotation == 90 || rotation == 270
            val w = (if (sideways) height else width).toFloat()
            val h = (if (sideways) width else height).toFloat()
            detector.process(img)
                .addOnSuccessListener { result.success(answer(it, w, h)) }
                .addOnFailureListener { result.success(emptyList<Any>()) }
        } catch (_: Exception) {
            result.success(emptyList<Any>())
        }
    }
}
