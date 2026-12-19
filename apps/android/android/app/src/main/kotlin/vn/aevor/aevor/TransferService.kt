package vn.aevor.aevor

import android.app.*
import android.content.*
import android.os.*
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// One engine owns the queue and SQLite connection, even while the view is detached.
object TransferRuntime {
    const val KEY="aevor-transfer"
    private val cache=io.flutter.embedding.engine.FlutterEngineCache.getInstance()
    private var owner: FlutterEngine? = null
    private var attached = false
    private var active = false
    private val handler = Handler(Looper.getMainLooper())
    private val release = Runnable {
        if (!attached && !active) {
            cache.remove(KEY)
            owner?.destroy()
            owner = null
        }
    }

    fun acquire(ctx: Context): FlutterEngine {
        attached = true
        handler.removeCallbacks(release)
        // Use Skia with the emulator's GLES driver on API 29. The Flutter
        // software surface can crash in the allocator on this x86_64 image.
        val legacyEmulator = Build.VERSION.SDK_INT == 29 && Build.HARDWARE == "ranchu"
        val flags = if (legacyEmulator) arrayOf("--enable-impeller=false") else emptyArray<String>()
        return owner ?: FlutterEngine(ctx.applicationContext,flags).also { owner = it; cache.put(KEY,it) }
    }

    private var uploading = false
    private var downloading = false
    fun busy(ctx: Context, value: Boolean, upload: Boolean = false) {
        val service = Intent(ctx,TransferService::class.java)
        val next = value || (if (upload) downloading else uploading)
        if (next != active) {
            if(next) ctx.startForegroundService(service) else ctx.stopService(service)
        }
        if(upload) uploading = value else downloading = value
        active = next
        if (!active && !attached) handler.postDelayed(release, 3000)
    }

    fun detach(app: Context, engine: FlutterEngine) {
        if(engine !== owner) return
        attached = false
        MethodChannel(engine.dartExecutor.binaryMessenger,"aevor").setMethodCallHandler { call,result ->
            try {
                when (call.method) {
                    "sourceOpen", "sourceRead", "sourceClose" -> UploadSource.handle(app,call,result)
                    "uploadBusy" -> { busy(app,call.arguments==true,true); result.success(null) }
                    "space" -> result.success(app.filesDir.usableSpace)
                    "busy" -> { busy(app,call.arguments==true); result.success(null) }
                    "progress" -> { TransferService.update(call.arguments as Int); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch(e:Exception){result.error("BACKGROUND_UNAVAILABLE",e.javaClass.simpleName,null)}
        }
        if(!active) handler.postDelayed(release,3000)
    }

    fun timeout(){
        uploading=false
        downloading=false
        owner?.let { MethodChannel(it.dartExecutor.binaryMessenger,"aevor").invokeMethod("timeout",null) }
        active=false
        if(!attached) handler.postDelayed(release,5000)
    }
}

class TransferService : Service() {
    companion object {
        private var current: TransferService?=null
        fun update(percent:Int) { current?.render(percent) }
    }
    private lateinit var builder: Notification.Builder
    private lateinit var wake: PowerManager.WakeLock

    private fun render(percent:Int){
        val message=builder.setProgress(100,percent.coerceIn(0,100),percent<0)
            .setContentText(if(percent<0) "USB   ↔   Android" else "USB   ↔   Android    ·    $percent%").build()
        startForeground(41,message)
    }

    override fun onBind(intent: Intent?) = null
    override fun onCreate(){
        super.onCreate()
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("data","Aevor",NotificationManager.IMPORTANCE_LOW))
        val open=PendingIntent.getActivity(this,1,Intent(this,MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),PendingIntent.FLAG_IMMUTABLE)
        builder=Notification.Builder(this,"data").setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle("Aevor").setOnlyAlertOnce(true).setOngoing(true).setContentIntent(open)
        render(-1)
        wake=getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"Aevor:download")
        wake.acquire(6*60*60*1000L)
        current=this
    }
    override fun onStartCommand(intent: Intent?,flags:Int,startId:Int)=START_NOT_STICKY
    override fun onTimeout(startId:Int,fgsType:Int){ TransferRuntime.timeout();stopSelf() }
    override fun onDestroy(){
        current=null
        if(::wake.isInitialized && wake.isHeld)wake.release()
        super.onDestroy()
    }
}
