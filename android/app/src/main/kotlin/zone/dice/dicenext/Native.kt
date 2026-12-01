package zone.dice.dicenext

object Native {
    val available: Boolean = try {
        try {
            System.loadLibrary("c++_shared")
        } catch (_: UnsatisfiedLinkError) {
            // Packaged with libdice-next.so; ignore if the linker already pulled it in.
        }
        System.loadLibrary("dice-next")
        true
    } catch (_: UnsatisfiedLinkError) {
        false
    } catch (_: ExceptionInInitializerError) {
        false
    }

    /** Triggers class initialization so libdice-next.so loads before Flutter's first frame. */
    fun preload(): Boolean = available

    /** Passes ConnectivityManager to c-ares so Drogon resolves public hostnames on Android. */
    @JvmStatic external fun initDns(connectivityManager: Any)

    /** Blocks until the core exits. Exit code 42 signals a panel-requested restart. */
    @JvmStatic external fun run(filesDir: String): Int

    @JvmStatic external fun stop()

    @JvmStatic external fun isRunning(): Boolean

    /** Native update service invokes this on the worker thread to launch the system installer. */
    @JvmStatic
    fun installApk(path: String): String = App.installUpdate(path)
}
