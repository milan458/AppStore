import Foundation

extension WidgetServices {
    /// Services that poll in the background. Each is cheap and skips work when it has nothing to do.
    static func startExtra() {
        NowPlayingService.shared.start()
        CalendarService.shared.start()
        AudioService.shared.start()
        WaterStore.shared.start()
        DownloadsService.shared.start()
        WeatherService.shared.start()
        TogglesService.shared.refresh()
        // v1.1
        ScreenshotsService.shared.start()
        BookmarksService.shared.start()
        CurrencyService.shared.start()
        BluetoothBatteryService.shared.start()
        // v1.4
        GitHubService.shared.start()
        // v1.5
        CountdownTimerModel.shared.start()
        EyeRestModel.shared.start()
        AlarmStore.shared.start()
    }
}
