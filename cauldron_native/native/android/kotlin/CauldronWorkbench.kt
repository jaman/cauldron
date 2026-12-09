package cauldron.app

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.net.URL
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

private val workbenchPictures = LruCache<String, Bitmap>(24)

private fun copyTextToClipboard(context: Context, text: String) {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText("text", text))
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun NodeInspector(node: UiNode, modifier: Modifier) {
    val parts = node.children.mapNotNull { CauldronUi.node(it) }
    val mainPart = parts.firstOrNull { it.type == "inspector_main" }
    val panePart = parts.firstOrNull { it.type == "inspector_pane" }
    val isOpen = node.props["open"] as? Boolean ?: true
    val minW = (node.double("min_width") ?: 240.0).toFloat()
    val maxW = (node.double("max_width") ?: 640.0).toFloat()
    var widthDp by remember { mutableFloatStateOf((node.double("width") ?: 360.0).toFloat().coerceIn(minW, maxW)) }
    val requestedWidth = (node.double("width") ?: 360.0).toFloat().coerceIn(minW, maxW)
    LaunchedEffect(requestedWidth) { widthDp = requestedWidth }

    val density = LocalDensity.current
    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val wide = maxWidth >= 700.dp
        if (wide) {
            Row(modifier = Modifier.fillMaxSize()) {
                Box(modifier = Modifier.weight(1f).fillMaxHeight()) {
                    InspectorMain(mainPart)
                }
                if (isOpen) {
                    Box(
                        modifier = Modifier
                            .width(8.dp)
                            .fillMaxHeight()
                            .pointerInput(node.id, minW, maxW) {
                                detectHorizontalDragGestures(
                                    onDragEnd = {
                                        if ("resize" in node.events) {
                                            UiEvents(node.id).send("resize", widthDp.toDouble())
                                        }
                                    },
                                    onHorizontalDrag = { _, dragAmount ->
                                        val deltaDp = with(density) { dragAmount.toDp().value }
                                        widthDp = (widthDp - deltaDp).coerceIn(minW, maxW)
                                    }
                                )
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        VerticalDivider()
                    }
                    Surface(
                        tonalElevation = 2.dp,
                        modifier = Modifier.width(widthDp.dp).fillMaxHeight()
                    ) {
                        InspectorPane(node, panePart)
                    }
                }
            }
        } else {
            Box(modifier = Modifier.fillMaxSize()) {
                InspectorMain(mainPart)
            }
            if (isOpen) {
                ModalBottomSheet(
                    onDismissRequest = {
                        if ("close" in node.events) UiEvents(node.id).send("close", null)
                    }
                ) {
                    Box(modifier = Modifier.fillMaxWidth().heightIn(min = 320.dp, max = 640.dp)) {
                        InspectorPane(node, panePart)
                    }
                }
            }
        }
    }
}

@Composable
private fun InspectorMain(mainPart: UiNode?) {
    if (mainPart == null) return
    if (mainPart.children.size == 1) {
        NodeView(mainPart.children.first())
    } else {
        Column(modifier = Modifier.fillMaxSize()) {
            mainPart.children.forEach { NodeView(it) }
        }
    }
}

@Composable
private fun InspectorPane(inspector: UiNode, panePart: UiNode?) {
    @Suppress("UNCHECKED_CAST")
    val tabs = (inspector.props["tabs"] as? List<Map<String, Any?>>).orEmpty()
    val active = inspector.double("active")?.toInt() ?: 0
    Column(modifier = Modifier.fillMaxSize()) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (tabs.isNotEmpty()) {
                Row(
                    modifier = Modifier.weight(1f).horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    tabs.forEachIndexed { index, tab ->
                        val selected = index == active
                        val title = tab["title"] as? String ?: ""
                        val icon = tab["icon"] as? String
                        val closable = tab["closable"] as? Boolean ?: true
                        Surface(
                            shape = RoundedCornerShape(8.dp),
                            color = if (selected) MaterialTheme.colorScheme.primaryContainer else Color.Transparent,
                            modifier = Modifier.clickable {
                                if ("select" in inspector.events) UiEvents(inspector.id).send("select", index)
                            }
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                if (icon != null) {
                                    Icon(iconFor(icon), contentDescription = null, modifier = Modifier.size(14.dp))
                                }
                                Text(
                                    title,
                                    style = MaterialTheme.typography.labelMedium,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                if (closable && "close" in inspector.events) {
                                    Icon(
                                        Icons.Filled.Close,
                                        contentDescription = "Close tab",
                                        modifier = Modifier
                                            .size(14.dp)
                                            .clickable { UiEvents(inspector.id).send("close", index) }
                                    )
                                }
                            }
                        }
                    }
                }
            } else {
                Text(
                    inspector.string("title") ?: "",
                    style = MaterialTheme.typography.titleSmall,
                    modifier = Modifier.weight(1f).padding(horizontal = 4.dp)
                )
            }
            if ("close" in inspector.events) {
                IconButton(
                    onClick = { UiEvents(inspector.id).send("close", null) },
                    modifier = Modifier.size(28.dp)
                ) {
                    Icon(Icons.Filled.Close, contentDescription = "Close Inspector", modifier = Modifier.size(16.dp))
                }
            }
        }
        HorizontalDivider()
        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            if (panePart != null) {
                val children = panePart.children.mapNotNull { CauldronUi.node(it) }
                val tabNodes = children.filter { it.type == "tab" }
                if (tabNodes.isNotEmpty()) {
                    val chosen = tabNodes[active.coerceIn(0, tabNodes.lastIndex)]
                    val shown = shownChildren(chosen)
                    if (shown.size == 1) NodeView(shown.first()) else Column { shown.forEach { NodeView(it) } }
                } else if (panePart.children.size == 1) {
                    NodeView(panePart.children.first())
                } else {
                    Column(modifier = Modifier.fillMaxSize()) { panePart.children.forEach { NodeView(it) } }
                }
            }
        }
    }
}

@Composable
internal fun NodeMarkdown(node: UiNode, modifier: Modifier) {
    val selectable = node.props["selectable"] as? Boolean ?: true
    val muted = node.bool("muted")
    val raw = node.bool("raw")
    val uriHandler = LocalUriHandler.current
    val onLink: (String) -> Unit = { url ->
        if ("link" in node.events) {
            UiEvents(node.id).send("link", url)
        } else {
            runCatching { uriHandler.openUri(url) }
        }
    }
    val onCopy: (String) -> Unit = { code ->
        if ("copy" in node.events) UiEvents(node.id).send("copy", code)
    }

    val body: @Composable () -> Unit = {
        if (raw) {
            Text(
                text = node.string("source") ?: "",
                fontFamily = FontFamily.Monospace,
                style = MaterialTheme.typography.bodySmall,
                color = if (muted) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface,
                modifier = modifier.fillMaxWidth()
            )
        } else {
            @Suppress("UNCHECKED_CAST")
            val blocks = (node.props["blocks"] as? List<Map<String, Any?>>).orEmpty()
            Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                blocks.forEach { block ->
                    MarkdownBlock(block, muted = muted, onLink = onLink, onCopy = onCopy)
                }
            }
        }
    }
    if (selectable) SelectionContainer { body() } else body()
}

@Composable
private fun MarkdownBlock(
    block: Map<String, Any?>,
    muted: Boolean,
    onLink: (String) -> Unit,
    onCopy: (String) -> Unit
) {
    val kind = block["kind"] as? String ?: "paragraph"
    val depth = (block["depth"] as? Number)?.toInt() ?: 0
    val baseColor = if (muted) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface
    val dark = isSystemInDarkTheme()
    when (kind) {
        "heading" -> {
            val level = (block["level"] as? Number)?.toInt() ?: 3
            val style = when (level) {
                1 -> MaterialTheme.typography.headlineMedium.copy(fontWeight = FontWeight.Bold)
                2 -> MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.Bold)
                3 -> MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.SemiBold)
                else -> MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold)
            }
            Text(buildMarkdownRuns(block["runs"], onLink), style = style, color = baseColor)
        }
        "item" -> {
            Row(modifier = Modifier.padding(start = (depth * 16).dp)) {
                Text(
                    (block["marker"] as? String ?: "•") + " ",
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Text(buildMarkdownRuns(block["runs"], onLink), color = baseColor)
            }
        }
        "quote" -> {
            Row(modifier = Modifier.padding(start = (depth * 12).dp)) {
                Box(
                    modifier = Modifier
                        .width(3.dp)
                        .height(20.dp)
                        .background(MaterialTheme.colorScheme.outline, RoundedCornerShape(2.dp))
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    buildMarkdownRuns(block["runs"], onLink),
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
        "code" -> {
            MarkdownCodeCard(
                code = block["code"] as? String ?: "",
                language = block["language"] as? String,
                title = null,
                runs = block[if (dark) "dark" else "light"],
                lineNumbers = false,
                copyable = true,
                onCopy = onCopy,
                modifier = Modifier.fillMaxWidth()
            )
        }
        "table" -> MarkdownTable(block, onLink)
        "rule" -> HorizontalDivider(modifier = Modifier.padding(vertical = 4.dp))
        else -> Text(
            buildMarkdownRuns(block["runs"], onLink),
            color = baseColor,
            modifier = Modifier.padding(start = (depth * 12).dp)
        )
    }
}

@Composable
private fun MarkdownTable(block: Map<String, Any?>, onLink: (String) -> Unit) {
    @Suppress("UNCHECKED_CAST")
    val headers = (block["headers"] as? List<Any?>).orEmpty()
    @Suppress("UNCHECKED_CAST")
    val rows = (block["rows"] as? List<List<Any?>>).orEmpty()
    val columns = max(headers.size, rows.maxOfOrNull { it.size } ?: 0)
    Surface(
        shape = RoundedCornerShape(8.dp),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        tonalElevation = 1.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.horizontalScroll(rememberScrollState()).padding(10.dp)) {
            if (headers.isNotEmpty()) {
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    for (col in 0 until columns) {
                        Text(
                            buildMarkdownRuns(headers.getOrNull(col), onLink),
                            style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold),
                            modifier = Modifier.width(120.dp)
                        )
                    }
                }
                HorizontalDivider(modifier = Modifier.padding(vertical = 6.dp))
            }
            rows.forEach { row ->
                Row(
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                    modifier = Modifier.padding(vertical = 4.dp)
                ) {
                    for (col in 0 until columns) {
                        Text(
                            buildMarkdownRuns(row.getOrNull(col), onLink),
                            style = MaterialTheme.typography.bodySmall,
                            modifier = Modifier.width(120.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
internal fun NodeCodeBlock(node: UiNode, modifier: Modifier) {
    val selectable = node.props["selectable"] as? Boolean ?: true
    val dark = isSystemInDarkTheme()
    val card: @Composable () -> Unit = {
        MarkdownCodeCard(
            code = node.string("code") ?: "",
            language = node.string("language"),
            title = node.string("title"),
            runs = node.props[if (dark) "dark" else "light"],
            lineNumbers = node.bool("line_numbers"),
            copyable = node.props["copyable"] as? Boolean ?: true,
            onCopy = { copied -> if ("copy" in node.events) UiEvents(node.id).send("copy", copied) },
            modifier = modifier.fillMaxWidth()
        )
    }
    if (selectable) SelectionContainer { card() } else card()
}

@Composable
private fun MarkdownCodeCard(
    code: String,
    language: String?,
    title: String?,
    runs: Any?,
    lineNumbers: Boolean,
    copyable: Boolean,
    onCopy: (String) -> Unit,
    modifier: Modifier
) {
    val context = LocalContext.current
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) {
        if (copied) {
            delay(1500)
            copied = false
        }
    }
    Surface(
        shape = RoundedCornerShape(8.dp),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        modifier = modifier
    ) {
        Column {
            if (!title.isNullOrEmpty() || !language.isNullOrEmpty() || copyable) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(MaterialTheme.colorScheme.surfaceContainer)
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (!title.isNullOrEmpty()) {
                        Text(title, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                        Spacer(Modifier.width(8.dp))
                    }
                    if (!language.isNullOrEmpty()) {
                        Text(
                            language,
                            style = MaterialTheme.typography.labelSmall,
                            fontFamily = FontFamily.Monospace,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    Spacer(Modifier.weight(1f))
                    if (copyable) {
                        TextButton(onClick = {
                            copyTextToClipboard(context, code)
                            onCopy(code)
                            copied = true
                        }) {
                            Icon(
                                if (copied) Icons.Filled.Check else iconFor("copy"),
                                contentDescription = null,
                                modifier = Modifier.size(14.dp)
                            )
                            Spacer(Modifier.width(4.dp))
                            Text(if (copied) "Copied" else "Copy", style = MaterialTheme.typography.labelSmall)
                        }
                    }
                }
                HorizontalDivider()
            }
            Row(modifier = Modifier.horizontalScroll(rememberScrollState()).padding(10.dp)) {
                if (lineNumbers) {
                    val count = max(1, code.split('\n').size)
                    Text(
                        (1..count).joinToString("\n"),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(end = 12.dp)
                    )
                }
                Text(
                    buildHighlightedCode(runs, code),
                    fontFamily = FontFamily.Monospace,
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }
    }
}

@Composable
private fun buildMarkdownRuns(raw: Any?, onLink: (String) -> Unit): AnnotatedString {
    val accent = MaterialTheme.colorScheme.primary
    val codeBg = MaterialTheme.colorScheme.surfaceContainerHighest
    return buildAnnotatedString {
        @Suppress("UNCHECKED_CAST")
        val runs = (raw as? List<Map<String, Any?>>).orEmpty()
        for (run in runs) {
            val text = run["text"] as? String ?: ""
            val start = length
            val link = run["link"] as? String
            if (link != null) {
                pushLink(
                    LinkAnnotation.Url(
                        url = link,
                        styles = TextLinkStyles(SpanStyle(color = accent, textDecoration = TextDecoration.Underline)),
                        linkInteractionListener = { onLink(link) }
                    )
                )
            }
            append(text)
            if (link != null) pop()
            val span = SpanStyle(
                fontWeight = if (run["bold"] == true) FontWeight.Bold else null,
                fontStyle = if (run["italic"] == true) FontStyle.Italic else null,
                fontFamily = if (run["code"] == true) FontFamily.Monospace else null,
                background = if (run["code"] == true) codeBg else Color.Unspecified,
                textDecoration = if (run["strike"] == true) TextDecoration.LineThrough else null
            )
            addStyle(span, start, length)
        }
    }
}

private fun buildHighlightedCode(raw: Any?, fallback: String): AnnotatedString {
    @Suppress("UNCHECKED_CAST")
    val runs = (raw as? List<Map<String, Any?>>).orEmpty()
    if (runs.isEmpty()) return AnnotatedString(fallback)
    return buildAnnotatedString {
        for (run in runs) {
            val text = run["text"] as? String ?: ""
            val start = length
            append(text)
            val hex = (run["color"] as? String) ?: (run["colour"] as? String)
            val span = SpanStyle(
                color = hex?.let(::hexColor) ?: Color.Unspecified,
                fontWeight = if (run["bold"] == true) FontWeight.Bold else null,
                fontStyle = if (run["italic"] == true) FontStyle.Italic else null
            )
            addStyle(span, start, length)
        }
    }
}

@Composable
private fun AlphaCheckerboard(modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.fillMaxSize()) {
        val square = 10.dp.toPx()
        val cols = ceil(size.width / square).toInt()
        val rows = ceil(size.height / square).toInt()
        val light = Color.White.copy(alpha = 0.88f)
        val dark = Color.Gray.copy(alpha = 0.32f)
        for (row in 0 until rows) {
            for (col in 0 until cols) {
                drawRect(
                    color = if ((row + col) % 2 == 0) light else dark,
                    topLeft = Offset(col * square, row * square),
                    size = Size(square, square)
                )
            }
        }
    }
}

@Composable
private fun WorkbenchBitmapImage(source: String?, asset: String?, modifier: Modifier = Modifier) {
    if (!asset.isNullOrEmpty()) {
        val id = cauldronAsset(asset)
        if (id != 0) {
            Image(painterResource(id), contentDescription = null, contentScale = ContentScale.Fit, modifier = modifier)
        }
        return
    }
    val key = source ?: ""
    val bitmap by produceState(workbenchPictures.get(key), key) {
        if (value == null && key.isNotEmpty()) {
            value = withContext(Dispatchers.IO) { loadWorkbenchBitmap(key) }?.also { workbenchPictures.put(key, it) }
        }
    }
    val loaded = bitmap
    if (loaded != null) {
        Image(loaded.asImageBitmap(), contentDescription = null, contentScale = ContentScale.Fit, modifier = modifier)
    } else if (key.isNotEmpty()) {
        Box(modifier = modifier, contentAlignment = Alignment.Center) {
            CircularProgressIndicator(modifier = Modifier.size(24.dp))
        }
    }
}

private fun loadWorkbenchBitmap(source: String): Bitmap? = runCatching {
    if (source.startsWith("http://") || source.startsWith("https://")) {
        URL(source).openStream().use { BitmapFactory.decodeStream(it) }
    } else {
        BitmapFactory.decodeFile(source)
    }
}.getOrNull()

@Composable
internal fun NodeImageViewer(node: UiNode, modifier: Modifier) {
    val minZoom = (node.double("min_zoom") ?: 0.25).toFloat()
    val maxZoom = (node.double("max_zoom") ?: 8.0).toFloat()
    var scale by remember { mutableFloatStateOf((node.double("zoom") ?: 1.0).toFloat()) }
    var offset by remember { mutableStateOf(Offset.Zero) }
    var alphaGrid by remember { mutableStateOf(node.bool("alpha_grid")) }
    var split by remember { mutableFloatStateOf((node.double("split") ?: 0.5).toFloat().coerceIn(0f, 1f)) }
    val hasCompare = !node.string("compare_source").isNullOrEmpty() || !node.string("compare_asset").isNullOrEmpty()

    LaunchedEffect(node.bool("alpha_grid")) { alphaGrid = node.bool("alpha_grid") }
    LaunchedEffect(node.double("split")) { node.double("split")?.let { split = it.toFloat().coerceIn(0f, 1f) } }
    LaunchedEffect(node.double("zoom")) { node.double("zoom")?.let { scale = it.toFloat().coerceIn(minZoom, maxZoom) } }

    Column(modifier = modifier.fillMaxSize()) {
        if (node.props["controls"] as? Boolean ?: true) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.surfaceContainer)
                    .padding(horizontal = 8.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                listOf("Fit" to (1f to "fit"), "100%" to (1f to "100%"), "200%" to (2f to "200%")).forEach { (label, pair) ->
                    OutlinedButton(onClick = {
                        scale = pair.first
                        offset = Offset.Zero
                        if ("zoom" in node.events) UiEvents(node.id).send("zoom", pair.first.toDouble())
                        if ("action" in node.events) UiEvents(node.id).send("action", pair.second)
                    }) {
                        Text(label, style = MaterialTheme.typography.labelSmall)
                    }
                }
                OutlinedButton(onClick = {
                    alphaGrid = !alphaGrid
                    if ("action" in node.events) UiEvents(node.id).send("action", "toggle_alpha")
                }) {
                    Text(if (alphaGrid) "Alpha: On" else "Alpha", style = MaterialTheme.typography.labelSmall)
                }
                Spacer(Modifier.weight(1f))
                if ("action" in node.events) {
                    IconButton(onClick = { UiEvents(node.id).send("action", "copy") }) {
                        Icon(iconFor("copy"), contentDescription = "Copy")
                    }
                    IconButton(onClick = { UiEvents(node.id).send("action", "save") }) {
                        Icon(iconFor("save"), contentDescription = "Save")
                    }
                }
            }
            HorizontalDivider()
        }
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .clipToBounds()
                .pointerInput(hasCompare, minZoom, maxZoom) {
                    if (!hasCompare) {
                        detectTransformGestures { _, pan, zoom, _ ->
                            val nextScale = (scale * zoom).coerceIn(minZoom, maxZoom)
                            scale = nextScale
                            offset = if (nextScale > 1.01f) offset + pan else Offset.Zero
                            if ("zoom" in node.events) UiEvents(node.id).send("zoom", nextScale.toDouble())
                        }
                    }
                },
            contentAlignment = Alignment.Center
        ) {
            if (alphaGrid) AlphaCheckerboard() else Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.06f)))
            if (hasCompare) {
                CompareWipeCanvas(
                    beforeSource = node.string("source"),
                    beforeAsset = node.string("asset"),
                    afterSource = node.string("compare_source"),
                    afterAsset = node.string("compare_asset"),
                    beforeLabel = node.string("before_label"),
                    afterLabel = node.string("after_label"),
                    split = split,
                    onSplit = { next ->
                        split = next
                        if ("split" in node.events) UiEvents(node.id).send("split", next.toDouble())
                    }
                )
            } else {
                WorkbenchBitmapImage(
                    source = node.string("source"),
                    asset = node.string("asset"),
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer(
                            scaleX = scale,
                            scaleY = scale,
                            translationX = offset.x,
                            translationY = offset.y
                        )
                )
            }
        }
        node.string("caption")?.takeIf { it.isNotEmpty() }?.let { caption ->
            Text(
                caption,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
            )
        }
    }
}

@Composable
internal fun NodeCompareView(node: UiNode, modifier: Modifier) {
    var split by remember { mutableFloatStateOf((node.double("split") ?: 0.5).toFloat().coerceIn(0f, 1f)) }
    var alphaGrid by remember { mutableStateOf(node.bool("alpha_grid")) }
    LaunchedEffect(node.double("split")) { node.double("split")?.let { split = it.toFloat().coerceIn(0f, 1f) } }
    LaunchedEffect(node.bool("alpha_grid")) { alphaGrid = node.bool("alpha_grid") }

    Column(modifier = modifier.fillMaxSize()) {
        if (node.props["controls"] as? Boolean ?: true) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(MaterialTheme.colorScheme.surfaceContainer)
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(node.string("before_label") ?: "Before", style = MaterialTheme.typography.labelSmall)
                Slider(
                    value = split,
                    onValueChange = { next ->
                        split = next
                        if ("split" in node.events) UiEvents(node.id).send("split", next.toDouble())
                    },
                    modifier = Modifier.weight(1f)
                )
                Text(node.string("after_label") ?: "After", style = MaterialTheme.typography.labelSmall)
                TextButton(onClick = {
                    alphaGrid = !alphaGrid
                    if ("action" in node.events) UiEvents(node.id).send("action", "toggle_alpha")
                }) {
                    Text(if (alphaGrid) "Alpha: On" else "Alpha", style = MaterialTheme.typography.labelSmall)
                }
            }
            HorizontalDivider()
        }
        Box(modifier = Modifier.weight(1f).fillMaxWidth().clipToBounds()) {
            if (alphaGrid) AlphaCheckerboard() else Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.06f)))
            CompareWipeCanvas(
                beforeSource = node.string("before_source"),
                beforeAsset = node.string("before_asset"),
                afterSource = node.string("after_source"),
                afterAsset = node.string("after_asset"),
                beforeLabel = node.string("before_label"),
                afterLabel = node.string("after_label"),
                split = split,
                onSplit = { next ->
                    split = next
                    if ("split" in node.events) UiEvents(node.id).send("split", next.toDouble())
                }
            )
        }
    }
}

@Composable
private fun CompareWipeCanvas(
    beforeSource: String?,
    beforeAsset: String?,
    afterSource: String?,
    afterAsset: String?,
    beforeLabel: String?,
    afterLabel: String?,
    split: Float,
    onSplit: (Float) -> Unit
) {
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .pointerInput(Unit) {
                detectHorizontalDragGestures { change, _ ->
                    if (size.width > 0) {
                        onSplit((change.position.x / size.width).coerceIn(0f, 1f))
                    }
                }
            }
    ) {
        WorkbenchBitmapImage(source = afterSource, asset = afterAsset, modifier = Modifier.fillMaxSize())
        WorkbenchBitmapImage(
            source = beforeSource,
            asset = beforeAsset,
            modifier = Modifier
                .fillMaxSize()
                .drawWithContent {
                    clipRect(right = size.width * split) {
                        this@drawWithContent.drawContent()
                    }
                }
        )
        Canvas(modifier = Modifier.fillMaxSize()) {
            val x = size.width * split
            drawLine(Color.White.copy(alpha = 0.9f), Offset(x, 0f), Offset(x, size.height), strokeWidth = 2.dp.toPx())
            drawCircle(Color.White, radius = 12.dp.toPx(), center = Offset(x, size.height / 2f))
        }
        Row(
            modifier = Modifier.fillMaxWidth().padding(8.dp).align(Alignment.TopCenter),
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            if (!beforeLabel.isNullOrEmpty()) {
                Surface(shape = CircleShape, color = Color.Black.copy(alpha = 0.55f)) {
                    Text(beforeLabel, color = Color.White, style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp))
                }
            }
            if (!afterLabel.isNullOrEmpty()) {
                Surface(shape = CircleShape, color = Color.Black.copy(alpha = 0.55f)) {
                    Text(afterLabel, color = Color.White, style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp))
                }
            }
        }
    }
}

@Composable
internal fun NodeAudioPlayer(node: UiNode, modifier: Modifier) {
    val context = LocalContext.current
    val source = node.string("source") ?: ""
    val peaks = (node.props["peaks"] as? List<*>).orEmpty().mapNotNull { (it as? Number)?.toFloat() }
    @Suppress("UNCHECKED_CAST")
    val markers = (node.props["markers"] as? List<Map<String, Any?>>).orEmpty()
    var isPlaying by remember { mutableStateOf(node.bool("playing")) }
    var currentSec by remember { mutableDoubleStateOf(node.double("position") ?: 0.0) }
    var durationSec by remember { mutableDoubleStateOf(node.double("duration") ?: 0.0) }

    val player = remember(source) {
        if (source.isEmpty()) null else ExoPlayer.Builder(context).build().apply {
            setMediaItem(MediaItem.fromUri(CauldronDevice.source(source)))
            prepare()
        }
    }

    DisposableEffect(player) {
        val current = player ?: return@DisposableEffect onDispose {}
        current.repeatMode = if (node.bool("loop")) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_READY && current.duration > 0) {
                    durationSec = current.duration / 1000.0
                }
                if (state == Player.STATE_ENDED) {
                    if ("end" in node.events) UiEvents(node.id).send("end")
                    if (!node.bool("loop")) isPlaying = false
                }
            }
        }
        current.addListener(listener)
        if (isPlaying) current.play()
        onDispose {
            current.removeListener(listener)
            current.release()
        }
    }

    LaunchedEffect(node.bool("playing")) {
        val wanted = node.bool("playing")
        if (wanted != isPlaying) {
            isPlaying = wanted
            if (wanted) player?.play() else player?.pause()
        }
    }

    LaunchedEffect(player, isPlaying) {
        while (player != null && isPlaying) {
            currentSec = player.currentPosition / 1000.0
            if (player.duration > 0) durationSec = player.duration / 1000.0
            if ("progress" in node.events) UiEvents(node.id).send("progress", currentSec)
            delay(100)
        }
    }

    val effectiveDuration = max(durationSec, max(node.double("duration") ?: 0.0, 0.001))
    val progress = (currentSec / effectiveDuration).toFloat().coerceIn(0f, 1f)
    val accent = MaterialTheme.colorScheme.primary
    val inactive = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.35f)
    val headColor = MaterialTheme.colorScheme.onSurface

    val seekTo: (Double) -> Unit = { seconds ->
        currentSec = seconds
        player?.seekTo((seconds * 1000.0).toLong())
        if ("seek" in node.events) UiEvents(node.id).send("seek", seconds)
    }

    Surface(
        shape = RoundedCornerShape(12.dp),
        tonalElevation = 2.dp,
        modifier = modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                IconButton(onClick = {
                    val next = !isPlaying
                    isPlaying = next
                    if (next) player?.play() else player?.pause()
                    if ("toggle" in node.events) UiEvents(node.id).send("toggle", next)
                }) {
                    Icon(
                        if (isPlaying) iconFor("pause") else Icons.Filled.PlayArrow,
                        contentDescription = if (isPlaying) "Pause" else "Play"
                    )
                }
                node.string("title")?.takeIf { it.isNotEmpty() }?.let { title ->
                    Text(title, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                } ?: Spacer(Modifier.weight(1f))
                Text(
                    "${formatAudioSeconds(currentSec)} / ${formatAudioSeconds(max(durationSec, node.double("duration") ?: 0.0))}",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            val bars = if (peaks.isEmpty()) List(48) { 0.35f } else peaks
            Canvas(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(52.dp)
                    .pointerInput(effectiveDuration) {
                        detectTapGestures { pos ->
                            if (size.width > 0) seekTo((pos.x / size.width).coerceIn(0f, 1f).toDouble() * effectiveDuration)
                        }
                    }
                    .pointerInput(effectiveDuration) {
                        detectHorizontalDragGestures { change, _ ->
                            if (size.width > 0) seekTo((change.position.x / size.width).coerceIn(0f, 1f).toDouble() * effectiveDuration)
                        }
                    }
            ) {
                val count = max(1, bars.size)
                val step = size.width / count
                val barW = max(2.dp.toPx(), step * 0.65f)
                val midY = size.height / 2f
                bars.forEachIndexed { index, amp ->
                    val frac = index.toFloat() / count
                    val barH = amp.coerceIn(0.08f, 1f) * size.height * 0.9f
                    val x = index * step + (step - barW) / 2f
                    drawRoundRect(
                        color = if (frac <= progress) accent else inactive,
                        topLeft = Offset(x, midY - barH / 2f),
                        size = Size(barW, barH),
                        cornerRadius = CornerRadius(barW / 2f, barW / 2f)
                    )
                }
                val headX = progress * size.width
                drawLine(headColor, Offset(headX, 0f), Offset(headX, size.height), strokeWidth = 2.dp.toPx())
            }
            if (markers.isNotEmpty()) {
                Row(
                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    markers.forEach { marker ->
                        val start = (marker["start"] as? Number)?.toDouble() ?: 0.0
                        val end = (marker["end"] as? Number)?.toDouble() ?: start
                        val active = currentSec >= start && currentSec <= max(end, start + 0.05)
                        Surface(
                            shape = RoundedCornerShape(6.dp),
                            color = if (active) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerHigh,
                            modifier = Modifier.clickable { seekTo(start) }
                        ) {
                            Text(
                                marker["label"] as? String ?: "",
                                style = MaterialTheme.typography.labelSmall,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}

private fun formatAudioSeconds(seconds: Double): String {
    val total = max(0, floor(seconds).toInt())
    return "${total / 60}:${(total % 60).toString().padStart(2, '0')}"
}

@Composable
internal fun NodeComposer(node: UiNode, modifier: Modifier) {
    var text by remember { mutableStateOf(node.string("value") ?: "") }
    val sent = remember { mutableListOf<String>() }
    val value = node.string("value") ?: ""
    val sendOnEnter = node.props["send_on_enter"] as? Boolean ?: true

    LaunchedEffect(value) {
        val echoed = sent.indexOf(value)
        if (echoed >= 0) {
            repeat(echoed + 1) { sent.removeAt(0) }
        } else if (value != text) {
            sent.clear()
            text = value
        }
    }

    OutlinedTextField(
        value = text,
        onValueChange = { next ->
            text = next
            if ("change" in node.events) {
                sent.add(next)
                UiEvents(node.id).send("change", next)
            }
        },
        placeholder = { Text(node.string("placeholder") ?: "") },
        enabled = LocalEnabled.current,
        minLines = 2,
        maxLines = 8,
        trailingIcon = if ("send" in node.events) {
            {
                IconButton(onClick = { UiEvents(node.id).send("send", text) }, enabled = LocalEnabled.current) {
                    Icon(Icons.AutoMirrored.Filled.Send, contentDescription = "Send")
                }
            }
        } else null,
        modifier = modifier
            .fillMaxWidth()
            .onPreviewKeyEvent { event ->
                if (sendOnEnter && event.type == KeyEventType.KeyDown && event.key == Key.Enter && !event.isShiftPressed) {
                    if ("send" in node.events) UiEvents(node.id).send("send", text)
                    true
                } else {
                    false
                }
            }
    )
}

@Composable
internal fun NodeShortcuts(node: UiNode, modifier: Modifier) {
    @Suppress("UNCHECKED_CAST")
    val bindings = (node.props["bindings"] as? List<Map<String, Any?>>).orEmpty()
    Box(
        modifier = modifier
            .size(0.dp)
            .onPreviewKeyEvent { event ->
                if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                val matched = bindings.indexOfFirst { binding -> matchesShortcut(event, binding) }
                if (matched >= 0) {
                    UiEvents(node.id).send("trigger", matched)
                    true
                } else {
                    false
                }
            }
    )
}

private fun matchesShortcut(event: androidx.compose.ui.input.key.KeyEvent, binding: Map<String, Any?>): Boolean {
    val keyName = (binding["key"] as? String ?: "").lowercase()
    val keyMatches = when (keyName) {
        "escape", "esc" -> event.key == Key.Escape
        "return", "enter" -> event.key == Key.Enter
        "tab" -> event.key == Key.Tab
        "delete", "backspace" -> event.key == Key.Backspace || event.key == Key.Delete
        "space" -> event.key == Key.Spacebar
        "up" -> event.key == Key.DirectionUp
        "down" -> event.key == Key.DirectionDown
        "left" -> event.key == Key.DirectionLeft
        "right" -> event.key == Key.DirectionRight
        else -> keyName.length == 1 && event.key.keyCode.toInt().toChar().lowercaseChar() == keyName[0]
    }
    if (!keyMatches) return false
    val mods = (binding["modifiers"] as? List<*>).orEmpty().map { it.toString().lowercase() }.toSet()
    val wantPrimary = "command" in mods || "cmd" in mods || "primary" in mods || "control" in mods || "ctrl" in mods
    val hasPrimary = event.isCtrlPressed || event.isMetaPressed
    val wantShift = "shift" in mods
    val wantAlt = "option" in mods || "alt" in mods
    return (wantPrimary == hasPrimary) && (wantShift == event.isShiftPressed) && (wantAlt == event.isAltPressed)
}

@Composable
internal fun NodeFileButton(node: UiNode, modifier: Modifier) {
    val enabled = LocalEnabled.current
    val request = node.double("request") ?: 0.0
    var lastRequest by remember { mutableDoubleStateOf(request) }

    val trigger = {
        val activity = CauldronActivity.current
        if (activity != null) {
            val mode = node.string("mode") ?: "open"
            val types = (node.props["types"] as? List<*>).orEmpty().map { it.toString() }
            val mimes = if (types.isEmpty()) arrayOf("*/*") else types.map(::workbenchMime).toTypedArray()
            when {
                mode == "save" -> {
                    val filename = node.string("filename")?.takeIf { it.isNotEmpty() } ?: "output"
                    CauldronDevice.launch(activity, ActivityResultContracts.CreateDocument(mimes.first()), filename) { uri ->
                        if (uri == null) {
                            if ("cancel" in node.events) UiEvents(node.id).send("cancel")
                        } else {
                            UiEvents(node.id).send("pick", uri.toString())
                        }
                    }
                }
                mode == "folder" -> {
                    CauldronDevice.launch(activity, ActivityResultContracts.OpenDocumentTree(), null) { uri ->
                        if (uri == null) {
                            if ("cancel" in node.events) UiEvents(node.id).send("cancel")
                        } else {
                            UiEvents(node.id).send("pick", uri.toString())
                        }
                    }
                }
                node.bool("multiple") -> {
                    CauldronDevice.launch(activity, ActivityResultContracts.OpenMultipleDocuments(), mimes) { uris ->
                        if (uris.isEmpty()) {
                            if ("cancel" in node.events) UiEvents(node.id).send("cancel")
                        } else {
                            UiEvents(node.id).send("pick", JSONArray(uris.map { it.toString() }))
                        }
                    }
                }
                else -> {
                    CauldronDevice.launch(activity, ActivityResultContracts.OpenDocument(), mimes) { uri ->
                        if (uri == null) {
                            if ("cancel" in node.events) UiEvents(node.id).send("cancel")
                        } else {
                            UiEvents(node.id).send("pick", uri.toString())
                        }
                    }
                }
            }
        }
    }

    LaunchedEffect(request) {
        if (request > lastRequest) trigger()
        lastRequest = request
    }

    val label: @Composable () -> Unit = {
        Icon(iconFor(node.string("icon") ?: "folder", node.string("android")), contentDescription = null)
        Spacer(Modifier.width(8.dp))
        Text(node.string("title") ?: "Choose…")
    }
    when (node.string("style")) {
        "prominent" -> Button(onClick = trigger, enabled = enabled, modifier = modifier) { label() }
        "bordered" -> OutlinedButton(onClick = trigger, enabled = enabled, modifier = modifier) { label() }
        "icon" -> IconButton(onClick = trigger, enabled = enabled, modifier = modifier) {
            Icon(iconFor(node.string("icon") ?: "folder", node.string("android")), contentDescription = node.string("title"))
        }
        else -> TextButton(onClick = trigger, enabled = enabled, modifier = modifier) { label() }
    }
}

private fun workbenchMime(type: String): String = when (type.lowercase()) {
    "image" -> "image/*"
    "video" -> "video/*"
    "audio" -> "audio/*"
    "pdf" -> "application/pdf"
    "text", "md", "txt" -> "text/*"
    else -> "*/*"
}

@Composable
internal fun NodeCopyButton(node: UiNode, modifier: Modifier) {
    val context = LocalContext.current
    val enabled = LocalEnabled.current
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) {
        if (copied) {
            delay(1500)
            copied = false
        }
    }
    val onTap = {
        val text = node.string("text") ?: ""
        copyTextToClipboard(context, text)
        copied = true
        if ("copy" in node.events) UiEvents(node.id).send("copy", text)
    }
    val title = if (copied) node.string("copied_title") ?: "Copied" else node.string("title") ?: "Copy"
    val icon = if (copied) Icons.Filled.Check else iconFor(node.string("icon") ?: "copy", node.string("android"))
    val label: @Composable () -> Unit = {
        Icon(icon, contentDescription = null, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text(title)
    }
    when (node.string("style")) {
        "prominent" -> Button(onClick = onTap, enabled = enabled, modifier = modifier) { label() }
        "bordered" -> OutlinedButton(onClick = onTap, enabled = enabled, modifier = modifier) { label() }
        "icon" -> IconButton(onClick = onTap, enabled = enabled, modifier = modifier) {
            Icon(icon, contentDescription = title)
        }
        else -> TextButton(onClick = onTap, enabled = enabled, modifier = modifier) { label() }
    }
}
