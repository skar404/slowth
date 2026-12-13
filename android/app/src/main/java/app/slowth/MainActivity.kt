package app.slowth

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import app.slowth.ui.SlowthScreen
import app.slowth.ui.SlowthTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val app = application as SlowthApp
        setContent { SlowthTheme { SlowthScreen(app) } }
    }
}
