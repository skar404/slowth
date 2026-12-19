package app.slowth.ui

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext

// Moss green from the iOS app and README badge (#3f6b4b).
private val Moss = Color(0xFF3F6B4B)
private val MossLight = Color(0xFF9CCBA6)

@Composable
fun SlowthTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val ctx = LocalContext.current
    val scheme = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> if (dark) dynamicDarkColorScheme(ctx) else dynamicLightColorScheme(ctx)
        dark -> darkColorScheme(primary = MossLight, secondary = MossLight)
        else -> lightColorScheme(primary = Moss, secondary = Moss)
    }
    MaterialTheme(colorScheme = scheme, content = content)
}
