package com.scannerpro.scanner_pro_mobile

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.ToneGenerator
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.sin

/**
 * Generates and plays a crisp, hardware-scanner-style 2400 Hz beep tone using `AudioTrack`
 * on the media stream so it plays reliably across Android devices even when notifications are muted.
 */
object ScanBeepPlayer {
    private const val SAMPLE_RATE = 44100
    private const val DURATION_MS = 85
    private const val FREQUENCY_HZ = 2400.0

    private val executor = Executors.newSingleThreadExecutor()

    private val pcmSamples: ShortArray by lazy {
        val numSamples = (SAMPLE_RATE * DURATION_MS) / 1000
        val fadeSamples = (SAMPLE_RATE * 5) / 1000 // 5ms smooth ramp to avoid pops
        val out = ShortArray(numSamples)
        for (i in 0 until numSamples) {
            val env = when {
                i < fadeSamples -> i.toDouble() / fadeSamples
                i > numSamples - fadeSamples -> (numSamples - i).toDouble() / fadeSamples
                else -> 1.0
            }
            val sample = sin(2.0 * PI * FREQUENCY_HZ * i / SAMPLE_RATE) * env * 0.75
            out[i] = (sample * Short.MAX_VALUE).toInt().toShort()
        }
        out
    }

    fun play() {
        executor.execute {
            try {
                val samples = pcmSamples
                val bufferBytes = samples.size * 2
                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(SAMPLE_RATE)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .setBufferSizeInBytes(bufferBytes)
                    .build()

                track.write(samples, 0, samples.size)
                track.play()
                Thread.sleep((DURATION_MS + 40).toLong())
                track.stop()
                track.release()
            } catch (_: Throwable) {
                // Fallback to ToneGenerator on STREAM_MUSIC
                try {
                    val tg = ToneGenerator(AudioManager.STREAM_MUSIC, 95)
                    tg.startTone(ToneGenerator.TONE_PROP_BEEP, 90)
                    Thread.sleep(130)
                    tg.release()
                } catch (_: Throwable) {
                }
            }
        }
    }
}
