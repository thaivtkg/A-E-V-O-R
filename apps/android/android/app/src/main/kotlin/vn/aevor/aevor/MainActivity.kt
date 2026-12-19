package vn.aevor.aevor

import android.app.*
import android.content.*
import android.net.*
import android.net.nsd.*
import android.os.*
import android.provider.MediaStore
import android.security.keystore.*
import android.util.Base64
import android.webkit.MimeTypeMap
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.*
import javax.crypto.spec.GCMParameterSpec
import kotlin.concurrent.thread

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        val engine=TransferRuntime.acquire(applicationContext)
        super.onCreate(savedInstanceState)
        if(!engine.dartExecutor.isExecutingDart) {
            engine.dartExecutor.executeDartEntrypoint(io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint.createDefault())
        }
    }
    override fun getCachedEngineId() = TransferRuntime.KEY
    override fun shouldDestroyEngineWithHost() = false
    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        TransferRuntime.detach(applicationContext,engine)
        super.cleanUpFlutterEngine(engine)
    }
    private val notifications=registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    private lateinit var channel: MethodChannel
    private val nsd by lazy { getSystemService(NsdManager::class.java) }
    private var listener: NsdManager.DiscoveryListener? = null
    private val prefs by lazy { getSharedPreferences("local",MODE_PRIVATE) }
    private val vault by lazy {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        store.getKey("aevor",null) as? SecretKey ?: KeyGenerator.getInstance("AES","AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder("aevor",KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build())
            generateKey()
        }
    }
    private fun save(text: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,vault)
        val encrypted = cipher.iv + cipher.doFinal(text.toByteArray())
        check(prefs.edit().putString("config",Base64.encodeToString(encrypted,Base64.NO_WRAP)).commit())
    }
    private fun load(): String {
        val data = Base64.decode(prefs.getString("config",null) ?: return "{}",Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE,vault,GCMParameterSpec(128,data,0,12))
        return String(cipher.doFinal(data,12,data.size-12),Charsets.UTF_8)
    }
    @Suppress("DEPRECATION")
    private fun found(info: NsdServiceInfo) {
        val id = info.attributes["id"]?.let { String(it) } ?: return
        val ips = if (Build.VERSION.SDK_INT>=34) info.hostAddresses else listOfNotNull(info.host)
        for (ip in ips.filterIsInstance<java.net.Inet4Address>()) {
            runOnUiThread { channel.invokeMethod("found",mapOf("id" to id,"ip" to ip.hostAddress,"port" to info.port,
                "name" to info.attributes["name"]?.let { String(it) })) }
        }
    }
    @Suppress("DEPRECATION")
    private fun resolve(service: NsdServiceInfo) {
        if (Build.VERSION.SDK_INT>=34) {
            val callback=object:NsdManager.ServiceInfoCallback {
                override fun onServiceInfoCallbackRegistrationFailed(errorCode:Int) {}
                override fun onServiceUpdated(info:NsdServiceInfo) { found(info); nsd.unregisterServiceInfoCallback(this) }
                override fun onServiceLost() { nsd.unregisterServiceInfoCallback(this) }
                override fun onServiceInfoCallbackUnregistered() {}
            }
            nsd.registerServiceInfoCallback(service,mainExecutor,callback)
        } else nsd.resolveService(service,object:NsdManager.ResolveListener {
            override fun onResolveFailed(s:NsdServiceInfo,error:Int) {}
            override fun onServiceResolved(info:NsdServiceInfo) = found(info)
        })
    }
    private var multicast: android.net.wifi.WifiManager.MulticastLock? = null
    private val releaseLock = Runnable {
        multicast?.let { if(it.isHeld) it.release() }
    }
    private val scanHandler = Handler(Looper.getMainLooper())
    private fun discover() {
        val wifi=applicationContext.getSystemService(android.net.wifi.WifiManager::class.java)
        if(multicast==null) multicast=wifi?.createMulticastLock("Aevor:discovery")?.apply { setReferenceCounted(false) }
        multicast?.let { if(!it.isHeld) it.acquire() }
        scanHandler.removeCallbacks(releaseLock)
        scanHandler.postDelayed(releaseLock,15000)
        listener?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        val next=object:NsdManager.DiscoveryListener {
            override fun onServiceFound(service:NsdServiceInfo) = resolve(service)
            override fun onServiceLost(s:NsdServiceInfo) {}
            override fun onDiscoveryStarted(t:String) {}
            override fun onDiscoveryStopped(t:String) {}
            override fun onStartDiscoveryFailed(t:String,e:Int) { listener=null }
            override fun onStopDiscoveryFailed(t:String,e:Int) {}
        }
        listener=next
        nsd.discoverServices("_aevor._tcp",NsdManager.PROTOCOL_DNS_SD,next)
    }
    private var pending:Pair<File,MethodChannel.Result>?=null
    private var uploadPick: MethodChannel.Result? = null
    private val documents = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        val reply = uploadPick
        uploadPick = null
        reply?.success(uris.distinct().map { it.toString() })
    }
    private val picker=registerForActivityResult(ActivityResultContracts.CreateDocument("*/*")) { uri ->
        val pair=pending ?: return@registerForActivityResult
        pending=null
        if (uri==null) pair.second.success(false) else copy(pair.first,uri,pair.second,false)
    }
    private fun copy(file:File,uri:Uri,result:MethodChannel.Result,media:Boolean) {
        thread {
            try {
                requireNotNull(contentResolver.openOutputStream(uri)).use { out -> file.inputStream().use { it.copyTo(out) } }
                if(media) contentResolver.update(uri,ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) },null,null)
                result.success(true)
            } catch(e:Exception) {
                if(media) runCatching { contentResolver.delete(uri,null,null) }
                result.error("EXPORT_FAILED",e.javaClass.simpleName,null)
            }
        }
    }
    override fun configureFlutterEngine(engine:FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel=MethodChannel(engine.dartExecutor.binaryMessenger,"aevor")
        channel.setMethodCallHandler { call,result ->
            try {

                when(call.method) {
                    "pickUpload" -> {
                        check(uploadPick == null)
                        uploadPick = result
                        try {
                            documents.launch(if (call.arguments == true) arrayOf("image/*","video/*") else arrayOf("*/*"))
                        } catch(e:Exception) {
                            uploadPick = null
                            throw e
                        }
                    }
                    "sourceOpen", "sourceRead", "sourceClose" -> UploadSource.handle(applicationContext,call,result)
                    "uploadBusy" -> { TransferRuntime.busy(applicationContext,call.arguments==true,true); result.success(null) }
                    "read" -> result.success(load())
                    "write" -> { save(call.arguments as String); result.success(null) }
                    "scan" -> { discover();result.success(null) }
                    "base" -> result.success(filesDir.path)
                    "pdf" -> thread {
                        try {
                            val f=File(call.argument<String>("path")!!).canonicalFile
                            require(f.parentFile==cacheDir.canonicalFile && f.name.startsWith("preview-"))
                            val fd=ParcelFileDescriptor.open(f,ParcelFileDescriptor.MODE_READ_ONLY)
                            android.graphics.pdf.PdfRenderer(fd).use { pdf ->
                                pdf.openPage(call.argument<Int>("page")!!).use { page ->
                                    val scale=1600.0/maxOf(page.width,page.height)
                                    val bmp=android.graphics.Bitmap.createBitmap((page.width*scale).toInt(),(page.height*scale).toInt(),android.graphics.Bitmap.Config.ARGB_8888)
                                    bmp.eraseColor(android.graphics.Color.WHITE)
                                    page.render(bmp,null,null,android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                    val out=java.io.ByteArrayOutputStream()
                                    bmp.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out)
                                    bmp.recycle()
                                    result.success(mapOf("count" to pdf.pageCount,"image" to out.toByteArray()))
                                }
                            }
                        } catch(e:Exception){result.error("PDF",e.javaClass.simpleName,null)}
                    }
                    "cache" -> result.success(cacheDir.path)
                    "space" -> result.success(filesDir.usableSpace)
                    "network" -> result.success(getSystemService(ConnectivityManager::class.java).activeNetwork!=null)
                    "busy" -> {
                        val enable=call.arguments==true
                        TransferRuntime.busy(applicationContext,enable)
                        result.success(null)
                        if(enable && Build.VERSION.SDK_INT>=33 && !prefs.getBoolean("notificationAsked",false) && !isFinishing){
                            prefs.edit().putBoolean("notificationAsked",true).apply()
                            notifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                        }
                    }
                    "progress" -> { TransferService.update(call.arguments as Int);result.success(null) }
                    "open","share","export","media" -> {
                        val f=File(call.arguments as String).canonicalFile
                        require(f.path.startsWith(File(filesDir,"offline").canonicalPath+"/") && f.isFile)
                        val type=MimeTypeMap.getSingleton().getMimeTypeFromExtension(f.extension.lowercase()) ?: "application/octet-stream"
                        when(call.method) {
                            "export" -> { check(pending==null);pending=f to result;picker.launch(f.name) }
                            "media" -> {
                                val dest=requireNotNull(contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI,ContentValues().apply {
                                    put(MediaStore.MediaColumns.DISPLAY_NAME,f.name)
                                    put(MediaStore.MediaColumns.MIME_TYPE,type)
                                    put(MediaStore.MediaColumns.IS_PENDING,1)
                                }))
                                copy(f,dest,result,true)
                            }
                            else -> {
                                val uri=FileProvider.getUriForFile(this,"vn.aevor.aevor.files",f)
                                val intent=if(call.method=="open") Intent(Intent.ACTION_VIEW).setDataAndType(uri,type)
                                    else Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM,uri)
                                startActivity(Intent.createChooser(intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),"Aevor"))
                                result.success(null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch(e:Exception) {result.error("ANDROID_ERROR",e.javaClass.simpleName,null)}
        }
    }
    override fun onDestroy() {
        listener?.let { runCatching { nsd.stopServiceDiscovery(it) } }

        scanHandler.removeCallbacks(releaseLock)
        releaseLock.run()
        super.onDestroy()
    }
}
