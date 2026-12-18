package app.slowth

import android.app.Application
import app.slowth.policy.SettingsStore
import app.slowth.rules.RulesRepository
import app.slowth.stats.Counters

class SlowthApp : Application() {
    lateinit var settings: SettingsStore
        private set
    lateinit var rules: RulesRepository
        private set
    lateinit var counters: Counters
        private set

    override fun onCreate() {
        super.onCreate()
        settings = SettingsStore(this)
        rules = RulesRepository(this)
        counters = Counters(this)
    }
}
