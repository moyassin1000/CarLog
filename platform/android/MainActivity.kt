package com.moyassin.carlog
import android.Manifest
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.widget.RemoteViews
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val handler = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private fun permitted() = Build.VERSION.SDK_INT < 31 || checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
    private fun paired(): List<Map<String,String>> {
        val adapter = getSystemService(BluetoothManager::class.java).adapter ?: return emptyList()
        return adapter.bondedDevices.map { mapOf("name" to (it.name ?: "Bluetooth"), "address" to it.address) }
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger,"carlog/native").setMethodCallHandler { call, result ->
            when(call.method) {
                "paired" -> {
                    if (!permitted()) {
                        if(pending != null) { result.error("BUSY","Permission pending",null); return@setMethodCallHandler }
                        pending=result
                        requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT),701)
                    } else try { result.success(paired()) } catch(e:Exception){result.error("BT","Bluetooth unavailable",null)}
                }
                "obdRead" -> {
                    val address=call.argument<String>("address")
                    if(!permitted() || address==null){result.error("BT","Pair and permit first",null);return@setMethodCallHandler}
                    worker.execute {
                        var socket:BluetoothSocket?=null
                        var timeout:Runnable?=null
                        try {
                            val adapter=getSystemService(BluetoothManager::class.java).adapter ?: error("Bluetooth unavailable")
                            val device=adapter.bondedDevices.firstOrNull {it.address==address} ?: error("Not paired")
                            val s=device.createRfcommSocketToServiceRecord(UUID.fromString("00001101-0000-1000-8000-00805F9B34FB"))
                            socket=s
                            val closer=Runnable {try{s.close()}catch(_:Exception){}}
                            timeout=closer
                            handler.postDelayed(closer,25000)
                            s.connect()
                            val input=s.inputStream;val output=s.outputStream
                            fun ask(cmd:String):String {
                                output.write((cmd+"\r").toByteArray(Charsets.US_ASCII));output.flush()
                                val b=StringBuilder()
                                while(b.length<4096){val x=input.read();if(x<0)break;if(x==62)break;b.append(x.toChar())}
                                return b.toString().trim()
                            }
                            // Adapter setup and SAE read-only modes 01, 03; no clearing or writes.
                            for(cmd in listOf("ATZ","ATE0","ATL0","ATS1","ATH0","ATSP0"))ask(cmd)
                            val out=listOf("RPM (010C)" to "010C","Speed (010D)" to "010D","Coolant (0105)" to "0105","Voltage (ATRV)" to "ATRV","Stored DTC (03)" to "03").joinToString("\n\n"){(label,cmd)->label+"\n"+ask(cmd)}
                            handler.post{result.success(out)}
                        }catch(e:Exception){handler.post{result.error("OBD","Adapter read failed or timed out",null)}}
                        finally{timeout?.let{handler.removeCallbacks(it)};try{socket?.close()}catch(_:Exception){}}
                    }
                }
                "widget" -> {
                    getSharedPreferences("carlog_widget",MODE_PRIVATE).edit().putInt("odo",call.argument<Int>("odo")?:0).putInt("due",call.argument<Int>("due")?:0).apply()
                    CarLogWidget.refresh(this);result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
    override fun onRequestPermissionsResult(code:Int, permissions:Array<out String>, grants:IntArray){
        super.onRequestPermissionsResult(code,permissions,grants)
        if(code==701){val r=pending;pending=null;if(r!=null){try{if(permitted())r.success(paired())else r.error("BT","Permission denied",null)}catch(e:Exception){r.error("BT","Unavailable",null)}}}
    }
    override fun onDestroy(){worker.shutdownNow();super.onDestroy()}
}
class CarLogWidget:AppWidgetProvider(){
    override fun onUpdate(context:Context,manager:AppWidgetManager,ids:IntArray){refresh(context)}
    companion object{
        fun refresh(context:Context){
            val manager=AppWidgetManager.getInstance(context)
            val data=context.getSharedPreferences("carlog_widget",Context.MODE_PRIVATE)
            val views=RemoteViews(context.packageName,R.layout.carlog_widget)
            views.setTextViewText(R.id.carlog_status, "CarLog • "+data.getInt("odo",0)+" km\nDue: "+data.getInt("due",0))
            val intent=Intent(context,MainActivity::class.java)
            val pending=PendingIntent.getActivity(context,0,intent,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            views.setOnClickPendingIntent(R.id.carlog_status,pending)
            manager.updateAppWidget(ComponentName(context,CarLogWidget::class.java),views)
        }
    }
}
