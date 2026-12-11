package com.unicornsonlsd.finamp

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.KeyEvent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.action.actionSendBroadcast
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider

private val COMPACT = DpSize(250.dp, 60.dp)
private val SMALL = DpSize(110.dp, 110.dp)
private val WIDE = DpSize(250.dp, 110.dp)
private val WIDE_TALL = DpSize(250.dp, 220.dp)
private val LARGE = DpSize(250.dp, 350.dp)

// Narrow cards only show the shuffle/repeat row when there is room for it.
private val NARROW_EXTRAS_MIN_HEIGHT = 120.dp

// Translucent card colours so the wallpaper shows through (glass look).
private const val GLASS_ALPHA = 0.62f
private val IDLE_BG = 0x99505050.toInt()
private val WHITE = 0xFFFFFFFF.toInt()

private val TILE = 48.dp
private const val ROW_TILES = 5

class FinampWidget : GlanceAppWidget() {
    // Exact size mode ensures the widget reacts directly to its actual bounding box on resize
    override val sizeMode: SizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        WidgetStore.refresh(context)
        provideContent {
            val snapshot by WidgetStore.state.collectAsState()
            val current = snapshot
            if (current != null) {
                WidgetContent(context, current.data, current.art, current.recents)
            }
        }
    }
}

private fun openApp(context: Context): Action =
    actionStartActivity(
        Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        },
    )

private fun openItem(context: Context, itemId: String): Action =
    actionStartActivity(
        Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse("finamp://widget/play/$itemId")
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        },
    )

private fun mediaKey(context: Context, keyCode: Int): Action =
    actionSendBroadcast(
        Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            component = ComponentName(context.packageName, "com.ryanheise.audioservice.MediaButtonReceiver")
            data = Uri.parse("finamp-widget://key/$keyCode")
            putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
        },
    )

@Composable
private fun GlassCard(
    bg: ColorProvider,
    padding: Dp = 14.dp,
    radius: Dp = 28.dp,
    content: @Composable () -> Unit,
) {
    Box(modifier = GlanceModifier.fillMaxSize().background(bg).cornerRadius(radius)) {
        Box(
            modifier = GlanceModifier
                .fillMaxSize()
                .background(ImageProvider(R.drawable.widget_glass_overlay)),
        ) {}
        Box(modifier = GlanceModifier.fillMaxSize().padding(padding)) {
            content()
        }
    }
}

@Composable
private fun WidgetContent(context: Context, data: WidgetData, art: ResolvedArt, recents: List<RecentTile>) {
    val size = LocalSize.current
    val wide = size.width >= WIDE.width
    val compact = wide && size.height < 135.dp
    val showGrid = wide && size.height >= LARGE.height && recents.isNotEmpty()
    val showRow = wide && !showGrid && size.height >= 200.dp && recents.isNotEmpty()
    val showVerticalRecents = !wide && size.height >= 220.dp && recents.isNotEmpty()
    val showNarrowExtras = size.height >= NARROW_EXTRAS_MIN_HEIGHT
    val accent = art.accent
    val tinted = data.isPlaying && accent != null
    val bgInt = if (tinted) accent!! else IDLE_BG
    val fgInt = if (tinted) WidgetArt.onColor(accent!!) else WHITE
    val bg = if (tinted) ColorProvider(Color(bgInt).copy(alpha = GLASS_ALPHA)) else ColorProvider(Color(IDLE_BG))
    val fg = ColorProvider(Color(fgInt))
    val title = if (data.hasTrack) data.title else "Finamp"
    val artist = if (data.hasTrack) data.artist else "Nothing playing"

    if (compact) {
        GlassCard(bg, padding = 8.dp, radius = 24.dp) {
            CompactPlayer(context, data, art, title, artist, fg, fgInt, bgInt)
        }
    } else if (wide) {
        GlassCard(bg) {
            if (showGrid || showRow) {
                Column(modifier = GlanceModifier.fillMaxSize()) {
                    WidePlayer(
                        context, data, art, title, artist, fg, fgInt, bgInt,
                        GlanceModifier.fillMaxWidth().height(100.dp),
                        48.dp, 36.dp, 100.dp,
                    )
                    Spacer(modifier = GlanceModifier.height(14.dp))
                    Divider(fgInt)
                    Spacer(modifier = GlanceModifier.height(14.dp))
                    Spacer(modifier = GlanceModifier.defaultWeight())
                    if (showGrid) {
                        RecentsGrid(context, recents, fgInt, fg)
                    } else {
                        RecentsRow(context, recents, fgInt, fg)
                    }
                    Spacer(modifier = GlanceModifier.defaultWeight())
                }
            } else {
                WidePlayer(context, data, art, title, artist, fg, fgInt, bgInt, GlanceModifier.fillMaxSize(), 52.dp, 38.dp, 84.dp)
            }
        }
    } else {
        // Narrow cards (2x2 up to 2x5)
        GlassCard(bg) {
            Column(modifier = GlanceModifier.fillMaxSize()) {
                Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                    ArtView(art, 80.dp, fgInt, GlanceModifier.clickable(openApp(context)))
                    Spacer(modifier = GlanceModifier.defaultWeight())
                    Column(horizontalAlignment = Alignment.End) {
                        Logo(fgInt, 18.dp)
                        Spacer(modifier = GlanceModifier.height(4.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            PlayButton(context, data, fgInt, bgInt, 36.dp)
                            Spacer(modifier = GlanceModifier.width(4.dp))
                            ControlIcon(R.drawable.ic_widget_next, fgInt, mediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT), 28.dp)
                        }
                        if (showNarrowExtras) {
                            // 2x2 layout: shuffle sits centered under play, repeat centered under skip
                            Spacer(modifier = GlanceModifier.height(4.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Box(
                                    modifier = GlanceModifier.width(36.dp).height(24.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    ShuffleIcon(context, data, fgInt, 24.dp)
                                }
                                Spacer(modifier = GlanceModifier.width(4.dp))
                                Box(
                                    modifier = GlanceModifier.width(28.dp).height(24.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    RepeatIcon(context, data, fgInt, 24.dp)
                                }
                            }
                        }
                    }
                }
                if (showVerticalRecents) {
                    Spacer(modifier = GlanceModifier.height(10.dp))
                    Text(
                        text = title,
                        style = TextStyle(color = fg, fontSize = 15.sp, fontWeight = FontWeight.Bold),
                        maxLines = 1,
                    )
                    Text(
                        text = artist,
                        style = TextStyle(color = fg, fontSize = 13.sp),
                        maxLines = 1,
                    )
                    Spacer(modifier = GlanceModifier.height(10.dp))
                    Divider(fgInt)
                    Spacer(modifier = GlanceModifier.height(8.dp))
                    Spacer(modifier = GlanceModifier.defaultWeight())
                    RecentsVertical(context, recents, fgInt, fg)
                    Spacer(modifier = GlanceModifier.defaultWeight())
                } else {
                    Spacer(modifier = GlanceModifier.defaultWeight())
                    Text(
                        text = title,
                        style = TextStyle(color = fg, fontSize = 15.sp, fontWeight = FontWeight.Bold),
                        maxLines = 1,
                    )
                    Text(
                        text = artist,
                        style = TextStyle(color = fg, fontSize = 13.sp),
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

@Composable
private fun Divider(fgInt: Int) {
    Box(
        modifier = GlanceModifier
            .fillMaxWidth()
            .height(2.dp)
            .background(ImageProvider(R.drawable.widget_divider_groove)),
    ) {}
}

@Composable
private fun CompactPlayer(
    context: Context,
    data: WidgetData,
    art: ResolvedArt,
    title: String,
    artist: String,
    fg: ColorProvider,
    fgInt: Int,
    bgInt: Int,
) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
        ArtView(art, 40.dp, fgInt, GlanceModifier.clickable(openApp(context)), 14.dp)
        Spacer(modifier = GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            Text(
                text = title,
                style = TextStyle(color = fg, fontSize = 15.sp, fontWeight = FontWeight.Bold),
                maxLines = 1,
            )
            Text(
                text = artist,
                style = TextStyle(color = fg, fontSize = 13.sp),
                maxLines = 1,
            )
        }
        Spacer(modifier = GlanceModifier.width(6.dp))
        // Logo stays in the top-right corner, controls sit below it.
        Column(modifier = GlanceModifier.fillMaxHeight(), horizontalAlignment = Alignment.End) {
            Logo(fgInt, 14.dp)
            Spacer(modifier = GlanceModifier.defaultWeight())
            Row(verticalAlignment = Alignment.CenterVertically) {
                ShuffleIcon(context, data, fgInt, 22.dp)
                Spacer(modifier = GlanceModifier.width(2.dp))
                ControlIcon(R.drawable.ic_widget_previous, fgInt, mediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS), 26.dp)
                Spacer(modifier = GlanceModifier.width(2.dp))
                PlayButton(context, data, fgInt, bgInt, 28.dp)
                Spacer(modifier = GlanceModifier.width(2.dp))
                ControlIcon(R.drawable.ic_widget_next, fgInt, mediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT), 26.dp)
                Spacer(modifier = GlanceModifier.width(2.dp))
                RepeatIcon(context, data, fgInt, 22.dp)
            }
        }
    }
}

@Composable
private fun WidePlayer(
    context: Context,
    data: WidgetData,
    art: ResolvedArt,
    title: String,
    artist: String,
    fg: ColorProvider,
    fgInt: Int,
    bgInt: Int,
    modifier: GlanceModifier,
    playSize: Dp,
    skipSize: Dp,
    artSize: Dp,
) {
    Row(modifier = modifier, verticalAlignment = Alignment.Top) {
        ArtView(art, artSize, fgInt, GlanceModifier.clickable(openApp(context)))
        Spacer(modifier = GlanceModifier.width(14.dp))
        Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
            Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                Column(modifier = GlanceModifier.defaultWeight()) {
                    Text(
                        text = title,
                        style = TextStyle(color = fg, fontSize = 17.sp, fontWeight = FontWeight.Bold),
                        maxLines = 1,
                    )
                    Text(
                        text = artist,
                        style = TextStyle(color = fg, fontSize = 14.sp),
                        maxLines = 1,
                    )
                }
                Logo(fgInt, 22.dp)
            }
            Spacer(modifier = GlanceModifier.defaultWeight())
            // In-line transport controls: [Shuffle] [Prev] [Play] [Next] [Repeat]
            Row(verticalAlignment = Alignment.CenterVertically) {
                ShuffleIcon(context, data, fgInt, 30.dp)
                Spacer(modifier = GlanceModifier.width(10.dp))
                ControlIcon(R.drawable.ic_widget_previous, fgInt, mediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS), skipSize)
                Spacer(modifier = GlanceModifier.width(10.dp))
                PlayButton(context, data, fgInt, bgInt, playSize)
                Spacer(modifier = GlanceModifier.width(10.dp))
                ControlIcon(R.drawable.ic_widget_next, fgInt, mediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT), skipSize)
                Spacer(modifier = GlanceModifier.width(10.dp))
                RepeatIcon(context, data, fgInt, 30.dp)
            }
        }
    }
}

@Composable
private fun ShuffleIcon(context: Context, data: WidgetData, fgInt: Int, size: Dp) {
    val on = data.isShuffled
    val tint = ColorProvider(Color(fgInt).copy(alpha = if (on) 1.0f else 0.5f))
    var boxModifier = GlanceModifier.size(size)
    if (on) {
        boxModifier = boxModifier
            .background(ColorProvider(Color(fgInt).copy(alpha = 0.25f)))
            .cornerRadius(size / 2)
    }
    Box(
        modifier = boxModifier.clickable(actionRunCallback<ToggleShuffleAction>()),
        contentAlignment = Alignment.Center,
    ) {
        Image(
            provider = ImageProvider(R.drawable.ic_widget_shuffle),
            contentDescription = if (on) "Shuffle on" else "Shuffle off",
            colorFilter = ColorFilter.tint(tint),
            modifier = GlanceModifier.size(size * 0.75f),
        )
    }
}

@Composable
private fun RepeatIcon(context: Context, data: WidgetData, fgInt: Int, size: Dp) {
    val icon = when (data.repeatMode) {
        "one" -> R.drawable.ic_widget_repeat_one
        "all" -> R.drawable.ic_widget_repeat
        else -> R.drawable.ic_widget_repeat_off
    }
    val alpha = if (data.repeatMode == "none") 0.6f else 1.0f
    Box(
        modifier = GlanceModifier.size(size).clickable(actionRunCallback<ToggleRepeatAction>()),
        contentAlignment = Alignment.Center,
    ) {
        Image(
            provider = ImageProvider(icon),
            contentDescription = "Repeat",
            colorFilter = ColorFilter.tint(ColorProvider(Color(fgInt).copy(alpha = alpha))),
            modifier = GlanceModifier.size(size * 0.75f),
        )
    }
}

@Composable
private fun RecentsVertical(context: Context, recents: List<RecentTile>, fgInt: Int, fg: ColorProvider) {
    val shown = recents.take(4).chunked(2)
    Column(modifier = GlanceModifier.fillMaxWidth()) {
        shown.forEach { rowTiles ->
            Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                rowTiles.forEach { tile ->
                    Column(modifier = GlanceModifier.defaultWeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                        RecentTileView(context, tile, fgInt, fg)
                    }
                }
                repeat(2 - rowTiles.size) {
                    Column(modifier = GlanceModifier.defaultWeight()) {}
                }
            }
            Spacer(modifier = GlanceModifier.height(6.dp))
        }
    }
}

@Composable
private fun RecentsRow(context: Context, recents: List<RecentTile>, fgInt: Int, fg: ColorProvider) {
    val shown = recents.take(ROW_TILES)
    Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        shown.forEach { tile ->
            Column(modifier = GlanceModifier.defaultWeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                RecentTileView(context, tile, fgInt, fg)
            }
        }
        repeat(ROW_TILES - shown.size) {
            Column(modifier = GlanceModifier.defaultWeight()) {}
        }
    }
}

@Composable
private fun RecentsGrid(context: Context, recents: List<RecentTile>, fgInt: Int, fg: ColorProvider) {
    val rows = recents.take(9).chunked(3)
    Column(modifier = GlanceModifier.fillMaxWidth()) {
        rows.forEach { rowTiles ->
            Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                rowTiles.forEach { tile ->
                    Column(modifier = GlanceModifier.defaultWeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                        RecentTileView(context, tile, fgInt, fg)
                    }
                }
                repeat(3 - rowTiles.size) {
                    Column(modifier = GlanceModifier.defaultWeight()) {}
                }
            }
            Spacer(modifier = GlanceModifier.height(4.dp))
        }
    }
}

@Composable
private fun RecentTileView(context: Context, tile: RecentTile, fgInt: Int, fg: ColorProvider) {
    Column(
        modifier = GlanceModifier.fillMaxWidth().clickable(openItem(context, tile.id)),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val bmp = tile.bitmap
        if (bmp != null) {
            Image(
                provider = ImageProvider(bmp),
                contentDescription = tile.name,
                contentScale = ContentScale.Crop,
                modifier = GlanceModifier.size(TILE).cornerRadius(8.dp),
            )
        } else {
            Box(
                modifier = GlanceModifier
                    .size(TILE)
                    .background(ColorProvider(Color(fgInt).copy(alpha = 0.2f)))
                    .cornerRadius(8.dp),
            ) {}
        }
        Text(
            text = tile.name,
            style = TextStyle(color = fg, fontSize = 10.sp, textAlign = TextAlign.Center),
            maxLines = 1,
            modifier = GlanceModifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun ArtView(
    art: ResolvedArt,
    size: Dp,
    placeholderTint: Int,
    modifier: GlanceModifier,
    radius: Dp = 14.dp,
) {
    val bmp = art.bitmap
    if (bmp != null) {
        Image(
            provider = ImageProvider(bmp),
            contentDescription = "Album art",
            contentScale = ContentScale.Crop,
            modifier = modifier.size(size).cornerRadius(radius),
        )
    } else {
        Box(
            modifier = modifier
                .size(size)
                .background(ColorProvider(Color(placeholderTint).copy(alpha = 0.2f)))
                .cornerRadius(radius),
        ) {}
    }
}

@Composable
private fun Logo(tint: Int, size: Dp) {
    Image(
        provider = ImageProvider(R.mipmap.white),
        contentDescription = "Finamp",
        colorFilter = ColorFilter.tint(ColorProvider(Color(tint))),
        modifier = GlanceModifier.size(size),
    )
}

@Composable
private fun ControlIcon(resId: Int, tint: Int, action: Action, size: Dp) {
    Box(modifier = GlanceModifier.size(size).clickable(action), contentAlignment = Alignment.Center) {
        Image(
            provider = ImageProvider(resId),
            contentDescription = null,
            colorFilter = ColorFilter.tint(ColorProvider(Color(tint))),
            modifier = GlanceModifier.size(size * 0.8f),
        )
    }
}

@Composable
private fun PlayButton(context: Context, data: WidgetData, fgInt: Int, bgInt: Int, size: Dp) {
    val action = when (data.state) {
        "playing" -> mediaKey(context, KeyEvent.KEYCODE_MEDIA_PAUSE)
        "paused" -> mediaKey(context, KeyEvent.KEYCODE_MEDIA_PLAY)
        else -> openApp(context)
    }
    val icon = if (data.isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
    Box(
        modifier = GlanceModifier
            .size(size)
            .background(ColorProvider(Color(fgInt)))
            .cornerRadius(size / 2)
            .clickable(action),
        contentAlignment = Alignment.Center,
    ) {
        Image(
            provider = ImageProvider(icon),
            contentDescription = if (data.isPlaying) "Pause" else "Play",
            colorFilter = ColorFilter.tint(ColorProvider(Color(bgInt or 0xFF000000.toInt()))),
            modifier = GlanceModifier.size(size * 0.55f),
        )
    }
}
