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
        TransferService.sync(uploading, downloading)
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
                    "progress" -> { TransferService.update(app,call.arguments as Map<*,*>); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch(e:Exception){result.error("BACKGROUND_UNAVAILABLE",e.javaClass.simpleName,null)}
        }
        if(!active) handler.postDelayed(release,3000)
    }

    fun timeout(){
        TransferService.sync(false,false)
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
        private val tasks = mutableMapOf<Boolean,Map<*,*>>()
        fun sync(upload:Boolean, download:Boolean) {
            for ((key,active) in listOf(true to upload,false to download)) {
                if(active) tasks.putIfAbsent(key,emptyMap<String,String>()) else tasks.remove(key)
            }
            current?.render()
        }

        fun update(ctx:Context, data:Map<*,*>) {
            val upload = data["upload"] == true
            if(data["finished"] == true) {
                ctx.getSystemService(NotificationManager::class.java)
                    .notify(if(upload) 44 else 43, message(ctx,upload,data,true))
            } else if(tasks.containsKey(upload)) {
                tasks[upload] = data
                current?.render()
            }
        }

        private fun message(ctx:Context, upload:Boolean, data:Map<*,*>, finished:Boolean=false):Notification {
            val open=PendingIntent.getActivity(ctx,1,Intent(ctx,MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),PendingIntent.FLAG_IMMUTABLE)
            val pct=(data["percent"] as? Int ?: -1).coerceIn(-1,100)
            val title=data["title"] as? String ?: if(upload) "Android → USB" else "USB → Android"
            val text=data["text"] as? String ?: "Aevor"
            val builder=Notification.Builder(ctx,"data")
                .setSmallIcon(if(upload) android.R.drawable.stat_sys_upload else android.R.drawable.stat_sys_download)
                .setContentTitle(title).setContentText(text).setContentIntent(open)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setOnlyAlertOnce(true).setOngoing(!finished).setAutoCancel(finished)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setShowWhen(finished)
            if(!finished) {
                builder.setProgress(100,pct.coerceAtLeast(0),pct<0)
                if(Build.VERSION.SDK_INT>=31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            return builder.build()
        }
    }
    private lateinit var wake: PowerManager.WakeLock

    private fun render(){
        val manager=getSystemService(NotificationManager::class.java)
        // Keep a stable foreground ID as either direction finishes first.
        val primary = !tasks.containsKey(false)
        startForeground(41,message(this,primary,tasks[primary] ?: emptyMap<String,String>()))
        if(tasks.size==2) manager.notify(42,message(this,true,tasks.getValue(true)))
        else manager.cancel(42)
    }

    override fun onBind(intent: Intent?) = null
    override fun onCreate(){
        super.onCreate()
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("data","Aevor",NotificationManager.IMPORTANCE_LOW))
        render()
        wake=getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"Aevor:download")
        wake.acquire(6*60*60*1000L)
        current=this
    }
    override fun onStartCommand(intent: Intent?,flags:Int,startId:Int)=START_NOT_STICKY
    override fun onTimeout(startId:Int,fgsType:Int){ TransferRuntime.timeout();stopSelf() }
    override fun onDestroy(){
        getSystemService(NotificationManager::class.java).cancel(42)
        current=null
        if(::wake.isInitialized && wake.isHeld)wake.release()
        super.onDestroy()
    }
}
