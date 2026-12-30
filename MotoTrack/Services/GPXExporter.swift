import Foundation

/// Exports a TrackSession as standard GPX 1.1 enriched with custom `<moto:*>` extensions
/// (velocity, heading, barometric elevation, GPS accuracy, calibrated lean/pitch/yaw,
/// AND lossless raw quaternion) so Blender can reconstruct the 3D ride precisely.
enum GPXExporter {
    struct ExportOutput {
        var fileURL: URL
        var report: AutoCalibrationReport
        var pointCount: Int
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func exportToTemporaryFile(
        session: TrackSession,
        autoCalibrate: Bool = true,
        fallbackReference: QuaternionData? = nil
    ) throws -> ExportOutput {
        let pointsToWrite: [TrackPoint]
        let report: AutoCalibrationReport

        if autoCalibrate {
            let result = PoseCalibrationEngine.calibrateForExport(
                session: session,
                fallbackReference: fallbackReference
            )
            pointsToWrite = result.calibratedPoints
            report = result.report
        } else {
            pointsToWrite = session.points
            report = AutoCalibrationReport(
                method: "live_calibration_as_recorded",
                referenceQuaternion: fallbackReference ?? .identity,
                segmentStart: nil,
                segmentEnd: nil,
                segmentDuration: 0,
                sampleCount: 0,
                summary: "使用骑行实时校准值直接导出（未执行最长稳定段重校准）"
            )
        }

        var xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="MotoTrack iOS"
             xmlns="http://www.topografix.com/GPX/1/1"
             xmlns:moto="https://mototrack.local/gpx/1"
             xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
             xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">
          <metadata>
            <name>\(escapeXML(session.name))</name>
            <time>\(isoFormatter.string(from: session.startTime))</time>
            <extensions>
              <moto:mountOrientation>\(session.mountOrientation.rawValue)</moto:mountOrientation>
              <moto:invertRoll>\(session.invertRoll ? "true" : "false")</moto:invertRoll>
              <moto:calibrationMethod>\(report.method)</moto:calibrationMethod>
              <moto:refQuat x="\(fmt(report.referenceQuaternion.x, 6))" y="\(fmt(report.referenceQuaternion.y, 6))" z="\(fmt(report.referenceQuaternion.z, 6))" w="\(fmt(report.referenceQuaternion.w, 6))"/>
              <moto:refSegmentDuration>\(fmt(report.segmentDuration, 2))</moto:refSegmentDuration>
              <moto:refSampleCount>\(report.sampleCount)</moto:refSampleCount>
        """
        if let w = session.weather {
            xml += """
                  <moto:district>\(escapeXML(w.regionName))</moto:district>
                  <moto:weather>\(escapeXML(w.conditionText))</moto:weather>
                  <moto:tempC>\(fmt(w.temperatureC, 1))</moto:tempC>
                  <moto:weatherBadge>\(escapeXML(w.badgeTitle))</moto:weatherBadge>
                  <moto:severeWeather>\(w.isSevere ? "true" : "false")</moto:severeWeather>
            """
        }
        xml += """
            </extensions>
          </metadata>
        """

        // Waypoints (<wpt>)
        for wp in session.waypoints {
            xml += """
              <wpt lat="\(fmt(wp.latitude, 7))" lon="\(fmt(wp.longitude, 7))">
                <ele>\(fmt(wp.elevation, 2))</ele>
                <time>\(isoFormatter.string(from: wp.timestamp))</time>
                <name>\(escapeXML(wp.label))</name>
              </wpt>
            """
        }

        xml += """
          <trk>
            <name>\(escapeXML(session.name))</name>
            <trkseg>
        """

        for p in pointsToWrite {
            let a = p.attitude
            let q = a.rawQuaternion
            xml += "      <trkpt lat=\"\(fmt(p.latitude, 7))\" lon=\"\(fmt(p.longitude, 7))\">\n"
            xml += "        <ele>\(fmt(p.fusedElevation, 2))</ele>\n"
            xml += "        <time>\(isoFormatter.string(from: p.timestamp))</time>\n"
            xml += "        <extensions>\n"
            xml += "          <moto:gpsEle>\(fmt(p.gpsAltitude, 2))</moto:gpsEle>\n"
            if let baro = p.baroRelativeElevation {
                xml += "          <moto:baroRelEle>\(fmt(baro, 3))</moto:baroRelEle>\n"
            }
            xml += "          <moto:speed>\(fmt(p.speed, 3))</moto:speed>\n"
            xml += "          <moto:course>\(fmt(p.course, 2))</moto:course>\n"
            if let heading = p.heading {
                xml += "          <moto:heading>\(fmt(heading, 2))</moto:heading>\n"
            }
            xml += "          <moto:hAcc>\(fmt(p.horizontalAccuracy, 2))</moto:hAcc>\n"
            xml += "          <moto:vAcc>\(fmt(p.verticalAccuracy, 2))</moto:vAcc>\n"
            xml += "          <moto:roll>\(fmt(a.roll, 2))</moto:roll>\n"
            xml += "          <moto:pitch>\(fmt(a.pitch, 2))</moto:pitch>\n"
            xml += "          <moto:yaw>\(fmt(a.yaw, 2))</moto:yaw>\n"
            xml += "          <moto:rawRoll>\(fmt(a.rawRoll, 2))</moto:rawRoll>\n"
            xml += "          <moto:rawPitch>\(fmt(a.rawPitch, 2))</moto:rawPitch>\n"
            xml += "          <moto:rawYaw>\(fmt(a.rawYaw, 2))</moto:rawYaw>\n"
            xml += "          <moto:rawQuat x=\"\(fmt(q.x, 6))\" y=\"\(fmt(q.y, 6))\" z=\"\(fmt(q.z, 6))\" w=\"\(fmt(q.w, 6))\"/>\n"
            xml += "          <moto:gLat>\(fmt(a.gLat, 4))</moto:gLat>\n"
            xml += "          <moto:gLon>\(fmt(a.gLon, 4))</moto:gLon>\n"
            xml += "          <moto:gyro>\(fmt(a.gyroRateDegPerSec, 2))</moto:gyro>\n"
            xml += "        </extensions>\n"
            xml += "      </trkpt>\n"
        }

        xml += """
            </trkseg>
          </trk>
        </gpx>
        """

        let safeName = session.name
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).gpx")
        try xml.write(to: fileURL, atomically: true, encoding: .utf8)

        return ExportOutput(
            fileURL: fileURL,
            report: report,
            pointCount: pointsToWrite.count
        )
    }

    private static func fmt(_ value: Double, _ decimals: Int) -> String {
        String(format: "%.\(decimals)f", value)
    }

    private static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
