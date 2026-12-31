package com.mototrack.app.service

import android.content.Context
import com.mototrack.app.model.AutoCalibrationReport
import com.mototrack.app.model.QuaternionData
import com.mototrack.app.model.TrackSession
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * Exports a TrackSession as standard GPX 1.1 with <moto:*> extensions.
 * 100% compatible with the iOS MotoTrack GPX 1.1 contract.
 */
object GPXExporter {

    data class ExportOutput(
        val file: File,
        val report: AutoCalibrationReport,
        val pointCount: Int
    )

    private val isoFormatter: DateTimeFormatter =
        DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)

    fun exportToCacheFile(
        context: Context,
        session: TrackSession,
        autoCalibrate: Boolean = true,
        fallbackReference: QuaternionData? = null
    ): ExportOutput {
        val pointsToWrite = if (autoCalibrate) {
            PoseCalibrationEngine.calibrateForExport(session, fallbackReference).calibratedPoints
        } else {
            session.points
        }

        val report = if (autoCalibrate) {
            PoseCalibrationEngine.calibrateForExport(session, fallbackReference).report
        } else {
            AutoCalibrationReport(
                method = "live_calibration_as_recorded",
                referenceQuaternion = fallbackReference ?: QuaternionData.IDENTITY,
                segmentStartMs = null,
                segmentEndMs = null,
                segmentDurationSec = 0.0,
                sampleCount = 0,
                summary = "使用骑行实时校准值直接导出（未执行最长稳定段重校准）"
            )
        }

        val sb = StringBuilder(pointsToWrite.size * 512 + 1024)
        sb.appendLine("""<?xml version="1.0" encoding="UTF-8"?>""")
        sb.appendLine("""<gpx version="1.1" creator="MotoTrack Android"""")
        sb.appendLine("""     xmlns="http://www.topografix.com/GPX/1/1"""")
        sb.appendLine("""     xmlns:moto="https://mototrack.local/gpx/1"""")
        sb.appendLine("""     xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"""")
        sb.appendLine("""     xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">""")
        sb.appendLine("""  <metadata>""")
        sb.appendLine("""    <name>${escapeXml(session.name)}</name>""")
        sb.appendLine("""    <time>${formatIso(session.startTimeMs)}</time>""")
        sb.appendLine("""    <extensions>""")
        sb.appendLine("""      <moto:mountOrientation>${session.mountOrientation.rawValue}</moto:mountOrientation>""")
        sb.appendLine("""      <moto:invertRoll>${if (session.invertRoll) "true" else "false"}</moto:invertRoll>""")
        sb.appendLine("""      <moto:calibrationMethod>${report.method}</moto:calibrationMethod>""")
        val rq = report.referenceQuaternion
        sb.appendLine("""      <moto:refQuat x="${fmt(rq.x, 6)}" y="${fmt(rq.y, 6)}" z="${fmt(rq.z, 6)}" w="${fmt(rq.w, 6)}"/>""")
        sb.appendLine("""      <moto:refSegmentDuration>${fmt(report.segmentDurationSec, 2)}</moto:refSegmentDuration>""")
        sb.appendLine("""      <moto:refSampleCount>${report.sampleCount}</moto:refSampleCount>""")
        sb.appendLine("""    </extensions>""")
        sb.appendLine("""  </metadata>""")

        for (wp in session.waypoints) {
            sb.appendLine("""  <wpt lat="${fmt(wp.latitude, 7)}" lon="${fmt(wp.longitude, 7)}">""")
            sb.appendLine("""    <ele>${fmt(wp.elevation, 2)}</ele>""")
            sb.appendLine("""    <time>${formatIso(wp.timestampMs)}</time>""")
            sb.appendLine("""    <name>${escapeXml(wp.label)}</name>""")
            sb.appendLine("""  </wpt>""")
        }

        sb.appendLine("""  <trk>""")
        sb.appendLine("""    <name>${escapeXml(session.name)}</name>""")
        sb.appendLine("""    <trkseg>""")

        for (p in pointsToWrite) {
            val a = p.attitude
            val q = a.rawQuaternion
            sb.appendLine("""      <trkpt lat="${fmt(p.latitude, 7)}" lon="${fmt(p.longitude, 7)}">""")
            sb.appendLine("""        <ele>${fmt(p.fusedElevation, 2)}</ele>""")
            sb.appendLine("""        <time>${formatIso(p.timestampMs)}</time>""")
            sb.appendLine("""        <extensions>""")
            sb.appendLine("""          <moto:gpsEle>${fmt(p.gpsAltitude, 2)}</moto:gpsEle>""")
            if (p.baroRelativeElevation != null) {
                sb.appendLine("""          <moto:baroRelEle>${fmt(p.baroRelativeElevation, 3)}</moto:baroRelEle>""")
            }
            sb.appendLine("""          <moto:speed>${fmt(p.speed, 3)}</moto:speed>""")
            sb.appendLine("""          <moto:course>${fmt(p.course, 2)}</moto:course>""")
            if (p.heading != null) {
                sb.appendLine("""          <moto:heading>${fmt(p.heading, 2)}</moto:heading>""")
            }
            sb.appendLine("""          <moto:hAcc>${fmt(p.horizontalAccuracy, 2)}</moto:hAcc>""")
            sb.appendLine("""          <moto:vAcc>${fmt(p.verticalAccuracy, 2)}</moto:vAcc>""")
            sb.appendLine("""          <moto:roll>${fmt(a.roll, 2)}</moto:roll>""")
            sb.appendLine("""          <moto:pitch>${fmt(a.pitch, 2)}</moto:pitch>""")
            sb.appendLine("""          <moto:yaw>${fmt(a.yaw, 2)}</moto:yaw>""")
            sb.appendLine("""          <moto:rawRoll>${fmt(a.rawRoll, 2)}</moto:rawRoll>""")
            sb.appendLine("""          <moto:rawPitch>${fmt(a.rawPitch, 2)}</moto:rawPitch>""")
            sb.appendLine("""          <moto:rawYaw>${fmt(a.rawYaw, 2)}</moto:rawYaw>""")
            sb.appendLine("""          <moto:rawQuat x="${fmt(q.x, 6)}" y="${fmt(q.y, 6)}" z="${fmt(q.z, 6)}" w="${fmt(q.w, 6)}"/>""")
            sb.appendLine("""          <moto:gLat>${fmt(a.gLat, 4)}</moto:gLat>""")
            sb.appendLine("""          <moto:gLon>${fmt(a.gLon, 4)}</moto:gLon>""")
            sb.appendLine("""          <moto:gyro>${fmt(a.gyroRateDegPerSec, 2)}</moto:gyro>""")
            sb.appendLine("""        </extensions>""")
            sb.appendLine("""      </trkpt>""")
        }

        sb.appendLine("""    </trkseg>""")
        sb.appendLine("""  </trk>""")
        sb.appendLine("""</gpx>""")

        val exportDir = File(context.cacheDir, "exports").apply { mkdirs() }
        val safeName = session.name
            .replace(" ", "_")
            .replace(":", "-")
            .replace("/", "-")
        val outFile = File(exportDir, "$safeName.gpx")
        outFile.writeText(sb.toString(), Charsets.UTF_8)

        return ExportOutput(
            file = outFile,
            report = report,
            pointCount = pointsToWrite.size
        )
    }

    private fun formatIso(epochMs: Long): String =
        isoFormatter.format(Instant.ofEpochMilli(epochMs))

    private fun fmt(value: Double, decimals: Int): String =
        String.format(Locale.US, "%.${decimals}f", value)

    private fun escapeXml(text: String): String = text
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")
        .replace("'", "&apos;")
}
