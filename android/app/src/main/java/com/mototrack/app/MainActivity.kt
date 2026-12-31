package com.mototrack.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddLocationAlt
import androidx.compose.material.icons.filled.DarkMode
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.mototrack.app.model.CalibrationConfig
import com.mototrack.app.model.MountOrientation
import com.mototrack.app.model.SamplingRate
import com.mototrack.app.model.TrackSession
import com.mototrack.app.model.UIRefreshMode
import com.mototrack.app.service.GPXExporter
import com.mototrack.app.service.LiveTelemetryState
import com.mototrack.app.service.RideRecorderService
import com.mototrack.app.service.RideRepository
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

private val BgDark = Color(0xFF090D16)
private val CardDark = Color(0xFF131A29)
private val AccentOrange = Color(0xFFFF8A2B)
private val AccentCyan = Color(0xFF38BDF8)
private val AccentRed = Color(0xFFEF4444)
private val TextSecondary = Color(0xFF94A3B8)

private val MotoColorScheme = darkColorScheme(
    primary = AccentOrange,
    secondary = AccentCyan,
    background = BgDark,
    surface = CardDark,
    onBackground = Color.White,
    onSurface = Color.White
)

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        RideRepository.ensureInitialized(this)
        setContent {
            MaterialTheme(colorScheme = MotoColorScheme) {
                MotoTrackAppRoot(
                    onKeepScreenOnChanged = { keepOn ->
                        if (keepOn) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                )
            }
        }
    }
}

@Composable
private fun MotoTrackAppRoot(onKeepScreenOnChanged: (Boolean) -> Unit) {
    val context = LocalContext.current
    val telemetry by RideRepository.telemetry.collectAsState()
    val liveAttitude by RideRepository.motionManager().attitudeFlow.collectAsState()
    val config by RideRepository.config.collectAsState()
    val sessions by RideRepository.sessions.collectAsState()

    var selectedTab by remember { mutableIntStateOf(0) }
    var lowPowerBlackout by remember { mutableStateOf(false) }

    // Keep screen awake on Dashboard unless in low-power blackout mode
    DisposableEffect(selectedTab, lowPowerBlackout) {
        onKeepScreenOnChanged(selectedTab == 0 && !lowPowerBlackout)
        onDispose { onKeepScreenOnChanged(false) }
    }

    val permissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { results ->
        val fineGranted = results[Manifest.permission.ACCESS_FINE_LOCATION] == true
        if (fineGranted) {
            RideRecorderService.startRecording(context)
        } else {
            Toast.makeText(context, "需要精确定位权限才能记录骑行轨迹", Toast.LENGTH_LONG).show()
        }
    }

    fun requestStartRecording() {
        val perms = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        val fineOk = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        if (fineOk) {
            RideRecorderService.startRecording(context)
        } else {
            permissionLauncher.launch(perms.toTypedArray())
        }
    }

    if (lowPowerBlackout) {
        BlackoutOverlay(
            telemetry = telemetry,
            leanDeg = liveAttitude.roll,
            onExit = { lowPowerBlackout = false }
        )
        return
    }

    Scaffold(
        containerColor = BgDark,
        bottomBar = {
            NavigationBar(containerColor = CardDark) {
                NavigationBarItem(
                    selected = selectedTab == 0,
                    onClick = { selectedTab = 0 },
                    icon = { Icon(Icons.Default.Speed, contentDescription = "仪表盘") },
                    label = { Text("仪表盘") }
                )
                NavigationBarItem(
                    selected = selectedTab == 1,
                    onClick = { selectedTab = 1 },
                    icon = { Icon(Icons.Default.History, contentDescription = "历史") },
                    label = { Text("历史") }
                )
                NavigationBarItem(
                    selected = selectedTab == 2,
                    onClick = { selectedTab = 2 },
                    icon = { Icon(Icons.Default.Tune, contentDescription = "校准") },
                    label = { Text("校准") }
                )
            }
        }
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
        ) {
            when (selectedTab) {
                0 -> DashboardScreen(
                    telemetry = telemetry,
                    leanDeg = liveAttitude.roll,
                    gLat = liveAttitude.gLat,
                    gLon = liveAttitude.gLon,
                    config = config,
                    onStart = { requestStartRecording() },
                    onStop = { RideRecorderService.stopRecording(context) },
                    onWaypoint = {
                        RideRecorderService.addWaypoint(context)
                        Toast.makeText(context, "已记录打点", Toast.LENGTH_SHORT).show()
                    },
                    onEnterBlackout = { lowPowerBlackout = true }
                )

                1 -> HistoryScreen(
                    sessions = sessions,
                    config = config,
                    onDelete = { RideRepository.deleteSession(it.id) }
                )

                2 -> CalibrationScreen(
                    config = config,
                    liveLean = liveAttitude.roll,
                    livePitch = liveAttitude.pitch
                )
            }
        }
    }
}

@Composable
private fun BlackoutOverlay(
    telemetry: LiveTelemetryState,
    leanDeg: Double,
    onExit: () -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .clickable { onExit() },
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = String.format(Locale.US, "%.0f", telemetry.speedKmh),
                color = Color(0xFF475569),
                fontSize = 72.sp,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = "km/h · 倾角 ${String.format(Locale.US, "%.1f°", abs(leanDeg))}",
                color = Color(0xFF334155),
                fontSize = 14.sp
            )
            Spacer(modifier = Modifier.height(24.dp))
            Text(
                text = "低功耗黑屏模式 · 点击屏幕退出",
                color = Color(0xFF1E293B),
                fontSize = 12.sp
            )
        }
    }
}

@Composable
private fun DashboardScreen(
    telemetry: LiveTelemetryState,
    leanDeg: Double,
    gLat: Double,
    gLon: Double,
    config: CalibrationConfig,
    onStart: () -> Unit,
    onStop: () -> Unit,
    onWaypoint: () -> Unit,
    onEnterBlackout: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        // Header row
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column {
                Text("摩刻", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Color.White)
                Text(
                    text = if (telemetry.isRecording) telemetry.statusText else "就绪 · ${config.effectiveMountOrientation.shortName}",
                    fontSize = 12.sp,
                    color = if (telemetry.isRecording) AccentCyan else TextSecondary
                )
            }
            IconButton(onClick = onEnterBlackout) {
                Icon(Icons.Default.DarkMode, contentDescription = "低功耗黑屏", tint = TextSecondary)
            }
        }

        // Lean Angle Gauge Card
        Card(
            colors = CardDefaults.cardColors(containerColor = CardDark),
            shape = RoundedCornerShape(20.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                LeanArcGauge(leanDeg = leanDeg)
                Spacer(modifier = Modifier.height(4.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceEvenly
                ) {
                    Text(
                        text = "最大左倾 ${String.format(Locale.US, "%.1f°", telemetry.maxLeftLean)}",
                        fontSize = 12.sp,
                        color = TextSecondary
                    )
                    Text(
                        text = "最大右倾 ${String.format(Locale.US, "%.1f°", telemetry.maxRightLean)}",
                        fontSize = 12.sp,
                        color = TextSecondary
                    )
                }
            }
        }

        // Speed + G-force Row
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Card(
                colors = CardDefaults.cardColors(containerColor = CardDark),
                shape = RoundedCornerShape(18.dp),
                modifier = Modifier.weight(1.2f)
            ) {
                Column(
                    modifier = Modifier.padding(16.dp),
                    horizontalAlignment = Alignment.Start
                ) {
                    Text("实时车速", fontSize = 12.sp, color = TextSecondary)
                    Text(
                        text = String.format(Locale.US, "%.0f", telemetry.speedKmh),
                        fontSize = 52.sp,
                        fontWeight = FontWeight.ExtraBold,
                        color = Color.White
                    )
                    Text(
                        text = "km/h · 极速 ${String.format(Locale.US, "%.0f", telemetry.maxSpeedKmh)}",
                        fontSize = 12.sp,
                        color = AccentOrange
                    )
                }
            }

            Card(
                colors = CardDefaults.cardColors(containerColor = CardDark),
                shape = RoundedCornerShape(18.dp),
                modifier = Modifier.weight(1f)
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text("摩擦圆 (G)", fontSize = 12.sp, color = TextSecondary)
                    Spacer(modifier = Modifier.height(6.dp))
                    FrictionCircle(gLat = gLat, gLon = gLon)
                    Spacer(modifier = Modifier.height(4.dp))
                    Text(
                        text = String.format(Locale.US, "侧 %.2f · 纵 %.2f", gLat, gLon),
                        fontSize = 11.sp,
                        color = TextSecondary
                    )
                }
            }
        }

        // Metrics Grid
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            MetricTile(
                label = "里程",
                value = String.format(Locale.US, "%.2f km", telemetry.distanceMeters / 1000.0),
                modifier = Modifier.weight(1f)
            )
            MetricTile(
                label = "时长",
                value = formatDuration(telemetry.elapsedSec),
                modifier = Modifier.weight(1f)
            )
            MetricTile(
                label = "海拔",
                value = String.format(Locale.US, "%.0f m", telemetry.altitudeMeters),
                modifier = Modifier.weight(1f)
            )
        }

        // Controls
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (!telemetry.isRecording) {
                Button(
                    onClick = onStart,
                    colors = ButtonDefaults.buttonColors(containerColor = AccentOrange),
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(54.dp)
                ) {
                    Icon(Icons.Default.PlayArrow, contentDescription = null, tint = Color.Black)
                    Spacer(modifier = Modifier.width(6.dp))
                    Text("开始骑行记录", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = Color.Black)
                }
            } else {
                OutlinedButton(
                    onClick = onWaypoint,
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier
                        .weight(1f)
                        .height(54.dp)
                ) {
                    Icon(Icons.Default.AddLocationAlt, contentDescription = null)
                    Spacer(modifier = Modifier.width(4.dp))
                    Text("打点 (${telemetry.waypointCount})")
                }
                Button(
                    onClick = onStop,
                    colors = ButtonDefaults.buttonColors(containerColor = AccentRed),
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier
                        .weight(1.3f)
                        .height(54.dp)
                ) {
                    Icon(Icons.Default.Stop, contentDescription = null, tint = Color.White)
                    Spacer(modifier = Modifier.width(4.dp))
                    Text("结束保存 (${telemetry.pointCount}点)", fontWeight = FontWeight.Bold, color = Color.White)
                }
            }
        }
    }
}

@Composable
private fun LeanArcGauge(leanDeg: Double) {
    val clamped = leanDeg.coerceIn(-60.0, 60.0).toFloat()
    val direction = when {
        leanDeg < -2.0 -> "左倾"
        leanDeg > 2.0 -> "右倾"
        else -> "直立"
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(148.dp),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.size(210.dp, 130.dp)) {
            val stroke = Stroke(width = 14.dp.toPx(), cap = StrokeCap.Round)
            val arcSize = Size(size.width - 20.dp.toPx(), size.width - 20.dp.toPx())
            val topLeft = Offset(10.dp.toPx(), 10.dp.toPx())
            // Track arc from 210 deg to 330 deg (120 deg span, top center = 270 deg)
            drawArc(
                color = Color(0xFF1E293B),
                startAngle = 210f,
                sweepAngle = 120f,
                useCenter = false,
                topLeft = topLeft,
                size = arcSize,
                style = stroke
            )
            // Active lean sweep from 270 deg
            val sweep = (clamped / 60f) * 60f
            val color = if (abs(clamped) >= 35f) AccentOrange else AccentCyan
            drawArc(
                color = color,
                startAngle = 270f,
                sweepAngle = sweep,
                useCenter = false,
                topLeft = topLeft,
                size = arcSize,
                style = stroke
            )
        }
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier.padding(top = 34.dp)
        ) {
            Text(
                text = String.format(Locale.US, "%.1f°", abs(leanDeg)),
                fontSize = 38.sp,
                fontWeight = FontWeight.ExtraBold,
                color = Color.White
            )
            Text(text = direction, fontSize = 13.sp, color = AccentOrange)
        }
    }
}

@Composable
private fun FrictionCircle(gLat: Double, gLon: Double) {
    Canvas(modifier = Modifier.size(78.dp)) {
        val r = size.minDimension / 2f
        val center = Offset(r, r)
        drawCircle(color = Color(0xFF1E293B), radius = r, center = center, style = Stroke(width = 2.dp.toPx()))
        drawCircle(color = Color(0xFF1E293B), radius = r * 0.5f, center = center, style = Stroke(width = 1.dp.toPx()))
        drawLine(Color(0xFF1E293B), Offset(0f, r), Offset(size.width, r), strokeWidth = 1.dp.toPx())
        drawLine(Color(0xFF1E293B), Offset(r, 0f), Offset(r, size.height), strokeWidth = 1.dp.toPx())

        val dx = (gLat.coerceIn(-1.2, 1.2) / 1.2).toFloat() * (r - 6.dp.toPx())
        val dy = (-gLon.coerceIn(-1.2, 1.2) / 1.2).toFloat() * (r - 6.dp.toPx())
        drawCircle(
            color = AccentOrange,
            radius = 5.dp.toPx(),
            center = Offset(center.x + dx, center.y + dy)
        )
    }
}

@Composable
private fun MetricTile(label: String, value: String, modifier: Modifier = Modifier) {
    Card(
        colors = CardDefaults.cardColors(containerColor = CardDark),
        shape = RoundedCornerShape(14.dp),
        modifier = modifier
    ) {
        Column(modifier = Modifier.padding(12.dp)) {
            Text(label, fontSize = 11.sp, color = TextSecondary)
            Spacer(modifier = Modifier.height(4.dp))
            Text(value, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Color.White)
        }
    }
}

@Composable
private fun HistoryScreen(
    sessions: List<TrackSession>,
    config: CalibrationConfig,
    onDelete: (TrackSession) -> Unit
) {
    val context = LocalContext.current
    var reportDialogText by remember { mutableStateOf<String?>(null) }

    if (reportDialogText != null) {
        AlertDialog(
            onDismissRequest = { reportDialogText = null },
            title = { Text("GPX 导出完成") },
            text = { Text(reportDialogText!!) },
            confirmButton = {
                TextButton(onClick = { reportDialogText = null }) { Text("好的") }
            }
        )
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(16.dp)
    ) {
        Text("历史轨迹 (${sessions.size})", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Color.White)
        Spacer(modifier = Modifier.height(12.dp))

        if (sessions.isEmpty()) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    text = "暂无骑行记录\n在仪表盘点击「开始骑行记录」即可生成轨迹",
                    color = TextSecondary,
                    textAlign = TextAlign.Center
                )
            }
        } else {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                items(sessions, key = { it.id }) { session ->
                    SessionCard(
                        session = session,
                        onExport = {
                            runCatching {
                                val output = GPXExporter.exportToCacheFile(
                                    context = context,
                                    session = session,
                                    autoCalibrate = config.autoCalibrateOnExport,
                                    fallbackReference = if (config.isCalibrated) config.mountReference else null
                                )
                                val uri = FileProvider.getUriForFile(
                                    context,
                                    "${context.packageName}.fileprovider",
                                    output.file
                                )
                                val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                    type = "application/gpx+xml"
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    putExtra(Intent.EXTRA_SUBJECT, "${session.name}.gpx")
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                context.startActivity(Intent.createChooser(shareIntent, "分享 GPX 轨迹"))
                                reportDialogText = "已导出 ${output.pointCount} 个轨迹点。\n\n${output.report.summary}"
                            }.onFailure { e ->
                                Toast.makeText(context, "导出失败: ${e.message}", Toast.LENGTH_LONG).show()
                            }
                        },
                        onDelete = { onDelete(session) }
                    )
                }
            }
        }
    }
}

@Composable
private fun SessionCard(
    session: TrackSession,
    onExport: () -> Unit,
    onDelete: () -> Unit
) {
    Card(
        colors = CardDefaults.cardColors(containerColor = CardDark),
        shape = RoundedCornerShape(16.dp),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(session.name, fontWeight = FontWeight.Bold, fontSize = 16.sp, color = Color.White)
                Row {
                    IconButton(onClick = onExport) {
                        Icon(Icons.Default.Share, contentDescription = "导出 GPX", tint = AccentCyan)
                    }
                    IconButton(onClick = onDelete) {
                        Icon(Icons.Default.Delete, contentDescription = "删除", tint = TextSecondary)
                    }
                }
            }
            Text(
                text = String.format(
                    Locale.US,
                    "%.2f km · 极速 %.0f km/h · 爬升 +%.0f m · %s",
                    session.totalDistanceMeters / 1000.0,
                    session.maxSpeedKmh,
                    session.totalElevationGain,
                    formatDuration(session.durationSec.toLong())
                ),
                fontSize = 13.sp,
                color = AccentOrange
            )
            Text(
                text = String.format(
                    Locale.US,
                    "左倾 %.1f° · 右倾 %.1f° · %d 个采样点",
                    session.maxLeftLean,
                    session.maxRightLean,
                    session.points.size
                ),
                fontSize = 12.sp,
                color = TextSecondary
            )
        }
    }
}

@Composable
private fun CalibrationScreen(
    config: CalibrationConfig,
    liveLean: Double,
    livePitch: Double
) {
    val context = LocalContext.current
    val dateFmt = remember { SimpleDateFormat("MM-dd HH:mm:ss", Locale.getDefault()) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Text("姿态校准与设置", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Color.White)

        Card(
            colors = CardDefaults.cardColors(containerColor = CardDark),
            shape = RoundedCornerShape(16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("车把直立基准校准", fontWeight = FontWeight.Bold, color = Color.White)
                Text(
                    text = String.format(Locale.US, "当前实时倾角：%.1f°  |  俯仰：%.1f°", liveLean, livePitch),
                    fontSize = 13.sp,
                    color = AccentCyan
                )
                Text(
                    text = if (config.isCalibrated && config.lastCalibratedAtMs != null) {
                        "已校准（${dateFmt.format(Date(config.lastCalibratedAtMs))} · ${config.effectiveMountOrientation.shortName}）"
                    } else {
                        "尚未手动校准（导出时将自动寻找最长直道巡航段归零）"
                    },
                    fontSize = 12.sp,
                    color = TextSecondary
                )
                Button(
                    onClick = {
                        RideRepository.calibrateNow()
                        Toast.makeText(context, "直立基准校准完成", Toast.LENGTH_SHORT).show()
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = AccentOrange),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Text("车辆扶正 · 立即校准", color = Color.Black, fontWeight = FontWeight.Bold)
                }
            }
        }

        Card(
            colors = CardDefaults.cardColors(containerColor = CardDark),
            shape = RoundedCornerShape(16.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("安装方向", fontWeight = FontWeight.Bold, color = Color.White)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    MountOrientation.entries.forEach { mode ->
                        FilterChip(
                            selected = config.mountOrientation == mode,
                            onClick = { RideRepository.updateConfig { it.copy(mountOrientation = mode) } },
                            label = { Text(mode.shortName, fontSize = 12.sp) }
                        )
                    }
                }

                Text("GPX 采样率", fontWeight = FontWeight.Bold, color = Color.White)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SamplingRate.entries.forEach { rate ->
                        FilterChip(
                            selected = config.samplingRate == rate,
                            onClick = { RideRepository.updateConfig { it.copy(samplingRate = rate) } },
                            label = { Text("${rate.hz} Hz", fontSize = 12.sp) }
                        )
                    }
                }

                Text("仪表刷新率", fontWeight = FontWeight.Bold, color = Color.White)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    UIRefreshMode.entries.forEach { mode ->
                        FilterChip(
                            selected = config.uiRefreshMode == mode,
                            onClick = { RideRepository.updateConfig { it.copy(uiRefreshMode = mode) } },
                            label = { Text(if (mode == UIRefreshMode.HIGH) "30 Hz 高刷" else "10 Hz 省电", fontSize = 12.sp) }
                        )
                    }
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("反转左/右倾角方向", color = Color.White, fontSize = 14.sp)
                    Switch(
                        checked = config.invertRoll,
                        onCheckedChange = { v -> RideRepository.updateConfig { it.copy(invertRoll = v) } }
                    )
                }

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text("导出时自动直道归零校准", color = Color.White, fontSize = 14.sp)
                    Switch(
                        checked = config.autoCalibrateOnExport,
                        onCheckedChange = { v -> RideRepository.updateConfig { it.copy(autoCalibrateOnExport = v) } }
                    )
                }

                Column {
                    Text(
                        text = String.format(Locale.US, "倾角平滑系数：%.2f（越小越稳）", config.smoothingFactor),
                        fontSize = 13.sp,
                        color = TextSecondary
                    )
                    Slider(
                        value = config.smoothingFactor.toFloat(),
                        onValueChange = { v ->
                            RideRepository.updateConfig { it.copy(smoothingFactor = v.toDouble()) }
                        },
                        valueRange = 0.08f..0.45f
                    )
                }
            }
        }

        Text(
            text = "摩刻 MotoTrack Android v${BuildConfig.VERSION_NAME} (Build ${BuildConfig.VERSION_CODE})\nGPX 1.1 <moto:*> 数据契约与 iOS 端完全互通",
            fontSize = 12.sp,
            color = TextSecondary,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 8.dp)
        )
    }
}

private fun formatDuration(totalSeconds: Long): String {
    val h = totalSeconds / 3600
    val m = (totalSeconds % 3600) / 60
    val s = totalSeconds % 60
    return if (h > 0) {
        String.format(Locale.US, "%d:%02d:%02d", h, m, s)
    } else {
        String.format(Locale.US, "%02d:%02d", m, s)
    }
}
