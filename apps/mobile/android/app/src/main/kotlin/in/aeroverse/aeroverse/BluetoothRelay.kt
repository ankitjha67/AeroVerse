package `in`.aeroverse.aeroverse

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import java.util.ArrayDeque
import java.util.UUID
import kotlin.random.Random

/**
 * Carries encrypted AeroVerse relay frames between nearby AeroVerse devices over Bluetooth Low Energy.
 *
 * Each device advertises the AeroVerse service and runs a GATT server, and it also scans for and
 * connects to other devices that advertise the service. Frames are split into chunks that fit the
 * connection MTU. The frames stay encrypted and signed; this class only moves their bytes.
 * It never turns Bluetooth on. If Bluetooth is off, it reports that and does nothing.
 */
class BluetoothRelay(
    private val context: Context,
    private val onFrame: (ByteArray) -> Unit,
    private val onStatus: (String) -> Unit,
) {
    companion object {
        val SERVICE: UUID = UUID.fromString("7a3e0c10-5b2f-4d6a-9c41-2f8e6b0a9d31")
        val WRITE: UUID = UUID.fromString("7a3e0c11-5b2f-4d6a-9c41-2f8e6b0a9d31")
        val NOTIFY: UUID = UUID.fromString("7a3e0c12-5b2f-4d6a-9c41-2f8e6b0a9d31")
        val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
        const val MAX_FRAME = 1200
        const val MAX_PEERS = 7
        const val HEADER = 6
        const val DEFAULT_CHUNK = 20 - HEADER

        fun requiredPermissions(): Array<String> {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                arrayOf(
                    Manifest.permission.BLUETOOTH_SCAN,
                    Manifest.permission.BLUETOOTH_CONNECT,
                    Manifest.permission.BLUETOOTH_ADVERTISE,
                )
            } else {
                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
            }
        }

        fun hasPermissions(context: Context): Boolean = requiredPermissions().all {
            context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private val adapter: BluetoothAdapter? get() = manager.adapter

    private var running = false
    private var server: BluetoothGattServer? = null
    private var notifyCharacteristic: BluetoothGattCharacteristic? = null
    private var advertising = false

    /** Devices connected to this device's GATT server, which have enabled notifications. */
    private val subscribers = LinkedHashMap<String, BluetoothDevice>()
    private val serverMtu = HashMap<String, Int>()
    private val serverQueues = HashMap<String, ArrayDeque<ByteArray>>()
    private val serverBusy = HashSet<String>()

    /** Connections this device opened to other devices' GATT servers. */
    private val clients = LinkedHashMap<String, BluetoothGatt>()
    private val clientReady = HashSet<String>()
    private val clientMtu = HashMap<String, Int>()
    private val clientQueues = HashMap<String, ArrayDeque<ByteArray>>()
    private val clientBusy = HashSet<String>()
    private val connecting = HashSet<String>()
    private val retryAfter = HashMap<String, Long>()

    private class Assembly(val count: Int) {
        val parts = arrayOfNulls<ByteArray>(count)
        var received = 0
        val started = System.currentTimeMillis()
    }

    private val assemblies = HashMap<String, Assembly>()

    val isRunning: Boolean get() = running

    fun peerCount(): Int = (subscribers.keys + clientReady).toSet().size

    private fun status(text: String) {
        handler.post { onStatus(text) }
    }

    fun start(): String {
        if (running) return describe()
        if (!hasPermissions(context)) {
            return "Bluetooth permission is needed before Bluetooth relay can start."
        }
        val current = adapter ?: return "This device has no Bluetooth adapter."
        // BLE_ON means Bluetooth Low Energy is available even when classic Bluetooth is off.
        // BluetoothAdapter.STATE_BLE_ON is 15 and is hidden from the public SDK.
        // Apps can see the adapter as off while Bluetooth Low Energy remains on, so isLeEnabled is read as well.
        val leEnabled = try {
            BluetoothAdapter::class.java.getMethod("isLeEnabled").invoke(current) as? Boolean ?: false
        } catch (_: Exception) {
            false
        }
        val bleAvailable = current.isEnabled || current.state == 15 || leEnabled
        if (!bleAvailable) {
            return "Bluetooth is off on this device. Turn it on in Android settings to use Bluetooth relay. AeroVerse does not turn Bluetooth on."
        }
        running = true
        try {
            openServer()
            startAdvertising()
            startScanning()
        } catch (_: SecurityException) {
            stop()
            return "Bluetooth permission is needed before Bluetooth relay can start."
        } catch (_: Exception) {
            stop()
            return "Bluetooth relay could not start on this device."
        }
        return describe()
    }

    fun describe(): String {
        if (!running) return "Bluetooth relay is off."
        val count = peerCount()
        return if (count == 0) {
            "Bluetooth relay is on. No nearby AeroVerse device is connected over Bluetooth yet."
        } else {
            "Bluetooth relay is on. Connected to $count nearby AeroVerse ${if (count == 1) "device" else "devices"} over Bluetooth."
        }
    }

    fun stop() {
        running = false
        val current = adapter
        try {
            if (advertising) current?.bluetoothLeAdvertiser?.stopAdvertising(advertiseCallback)
        } catch (_: Exception) {
        }
        advertising = false
        try {
            current?.bluetoothLeScanner?.stopScan(scanCallback)
        } catch (_: Exception) {
        }
        for (gatt in clients.values.toList()) {
            try {
                gatt.disconnect()
                gatt.close()
            } catch (_: Exception) {
            }
        }
        try {
            server?.close()
        } catch (_: Exception) {
        }
        server = null
        notifyCharacteristic = null
        clients.clear()
        clientReady.clear()
        clientQueues.clear()
        clientBusy.clear()
        subscribers.clear()
        serverQueues.clear()
        serverBusy.clear()
        connecting.clear()
        assemblies.clear()
        handler.removeCallbacksAndMessages(null)
    }

    /** Sends [frame] to every connected AeroVerse device. Returns how many connections accepted it. */
    fun send(frame: ByteArray): Int {
        if (!running || frame.isEmpty() || frame.size > MAX_FRAME) return 0
        var accepted = 0
        val transfer = Random.nextInt()
        for (address in subscribers.keys.toList()) {
            val device = subscribers[address] ?: continue
            val chunk = ((serverMtu[address] ?: 23) - 3 - HEADER).coerceAtLeast(DEFAULT_CHUNK)
            val queue = serverQueues.getOrPut(address) { ArrayDeque() }
            if (queue.size > 400) continue
            queue.addAll(chunks(frame, transfer, chunk))
            accepted += 1
            pumpServer(device)
        }
        for (address in clientReady.toList()) {
            val gatt = clients[address] ?: continue
            val chunk = ((clientMtu[address] ?: 23) - 3 - HEADER).coerceAtLeast(DEFAULT_CHUNK)
            val queue = clientQueues.getOrPut(address) { ArrayDeque() }
            if (queue.size > 400) continue
            queue.addAll(chunks(frame, transfer, chunk))
            accepted += 1
            pumpClient(gatt)
        }
        return accepted
    }

    private fun chunks(frame: ByteArray, transfer: Int, size: Int): List<ByteArray> {
        val count = (frame.size + size - 1) / size
        val result = ArrayList<ByteArray>(count)
        for (index in 0 until count) {
            val start = index * size
            val end = minOf(frame.size, start + size)
            val part = ByteArray(HEADER + end - start)
            part[0] = (transfer ushr 24).toByte()
            part[1] = (transfer ushr 16).toByte()
            part[2] = (transfer ushr 8).toByte()
            part[3] = transfer.toByte()
            part[4] = index.toByte()
            part[5] = count.toByte()
            System.arraycopy(frame, start, part, HEADER, end - start)
            result.add(part)
        }
        return result
    }

    private fun receiveChunk(source: String, value: ByteArray?) {
        synchronized(assemblies) {
            receiveChunkLocked(source, value)
        }
    }

    private fun receiveChunkLocked(source: String, value: ByteArray?) {
        if (value == null || value.size <= HEADER) return
        val index = value[4].toInt() and 0xff
        val count = value[5].toInt() and 0xff
        if (count == 0 || index >= count || count * (MAX_FRAME) < 0) return
        val transfer = ((value[0].toInt() and 0xff) shl 24) or ((value[1].toInt() and 0xff) shl 16) or
            ((value[2].toInt() and 0xff) shl 8) or (value[3].toInt() and 0xff)
        val key = "$source|$transfer"
        val now = System.currentTimeMillis()
        assemblies.entries.removeAll { now - it.value.started > 30_000 }
        if (assemblies.size > 64 && !assemblies.containsKey(key)) return
        val assembly = assemblies.getOrPut(key) { Assembly(count) }
        if (assembly.count != count) {
            assemblies.remove(key)
            return
        }
        if (assembly.parts[index] == null) {
            assembly.parts[index] = value.copyOfRange(HEADER, value.size)
            assembly.received += 1
        }
        if (assembly.received == count) {
            assemblies.remove(key)
            val size = assembly.parts.sumOf { it?.size ?: 0 }
            if (size > MAX_FRAME) return
            val frame = ByteArray(size)
            var offset = 0
            for (part in assembly.parts) {
                if (part == null) return
                System.arraycopy(part, 0, frame, offset, part.size)
                offset += part.size
            }
            handler.post { if (running) onFrame(frame) }
        }
    }

    // GATT server: other devices connect here and write chunks. This device notifies chunks back.

    private fun openServer() {
        val service = BluetoothGattService(SERVICE, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        val write = BluetoothGattCharacteristic(
            WRITE,
            BluetoothGattCharacteristic.PROPERTY_WRITE,
            BluetoothGattCharacteristic.PERMISSION_WRITE,
        )
        val notify = BluetoothGattCharacteristic(
            NOTIFY,
            BluetoothGattCharacteristic.PROPERTY_NOTIFY,
            BluetoothGattCharacteristic.PERMISSION_READ,
        )
        notify.addDescriptor(
            BluetoothGattDescriptor(
                CCCD,
                BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE,
            ),
        )
        service.addCharacteristic(write)
        service.addCharacteristic(notify)
        notifyCharacteristic = notify
        server = manager.openGattServer(context, serverCallback)
        server?.addService(service)
    }

    private val serverCallback = object : BluetoothGattServerCallback() {
        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                handler.post {
                    subscribers.remove(device.address)
                    serverQueues.remove(device.address)
                    serverBusy.remove(device.address)
                    serverMtu.remove(device.address)
                    status(describe())
                }
            }
        }

        override fun onMtuChanged(device: BluetoothDevice, mtu: Int) {
            handler.post { serverMtu[device.address] = mtu }
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?,
        ) {
            if (characteristic.uuid == WRITE && !preparedWrite && offset == 0) {
                receiveChunk("server|${device.address}", value)
            }
            if (responseNeeded) {
                try {
                    server?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
                } catch (_: SecurityException) {
                }
            }
        }

        override fun onDescriptorWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?,
        ) {
            if (descriptor.uuid == CCCD) {
                val enable = value != null && value.contentEquals(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                handler.post {
                    if (enable && (subscribers.size < MAX_PEERS || subscribers.containsKey(device.address))) {
                        subscribers[device.address] = device
                    } else {
                        subscribers.remove(device.address)
                    }
                    status(describe())
                }
            }
            if (responseNeeded) {
                try {
                    server?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
                } catch (_: SecurityException) {
                }
            }
        }

        override fun onNotificationSent(device: BluetoothDevice, status: Int) {
            handler.post {
                serverBusy.remove(device.address)
                pumpServer(device)
            }
        }
    }

    private fun pumpServer(device: BluetoothDevice) {
        if (!running || serverBusy.contains(device.address)) return
        val queue = serverQueues[device.address] ?: return
        val next = queue.poll() ?: return
        val characteristic = notifyCharacteristic ?: return
        val gattServer = server ?: return
        serverBusy.add(device.address)
        val started = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                gattServer.notifyCharacteristicChanged(device, characteristic, false, next) == BluetoothStatusCodes.SUCCESS
            } else {
                @Suppress("DEPRECATION")
                characteristic.value = next
                @Suppress("DEPRECATION")
                gattServer.notifyCharacteristicChanged(device, characteristic, false)
            }
        } catch (_: SecurityException) {
            false
        }
        if (!started) {
            serverBusy.remove(device.address)
        }
    }

    // Advertising and scanning.

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
            advertising = true
        }

        override fun onStartFailure(errorCode: Int) {
            advertising = false
            status("Bluetooth relay could not advertise this device. Other devices can still be reached if this device connects to them. Error $errorCode.")
        }
    }

    private fun startAdvertising() {
        val advertiser = adapter?.bluetoothLeAdvertiser ?: return
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_BALANCED)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
            .setConnectable(true)
            .build()
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(ParcelUuid(SERVICE))
            .build()
        advertiser.startAdvertising(settings, data, advertiseCallback)
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            handler.post { connect(result.device) }
        }

        override fun onBatchScanResults(results: MutableList<ScanResult>) {
            handler.post { results.forEach { connect(it.device) } }
        }
    }

    private fun startScanning() {
        val scanner = adapter?.bluetoothLeScanner ?: return
        val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE)).build()
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_BALANCED).build()
        scanner.startScan(listOf(filter), settings, scanCallback)
    }

    private fun connect(device: BluetoothDevice) {
        if (!running) return
        val address = device.address
        if (clients.containsKey(address) || connecting.contains(address)) return
        if (clients.size + connecting.size >= MAX_PEERS) return
        val wait = retryAfter[address]
        if (wait != null && System.currentTimeMillis() < wait) return
        connecting.add(address)
        try {
            val gatt = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                device.connectGatt(context, false, clientCallback, BluetoothDevice.TRANSPORT_LE)
            } else {
                device.connectGatt(context, false, clientCallback)
            }
            if (gatt != null) {
                clients[address] = gatt
            } else {
                connecting.remove(address)
            }
        } catch (_: SecurityException) {
            connecting.remove(address)
        }
    }

    // GATT client: this device connects to another device's server, writes chunks, and receives notifications.

    private val clientCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            val address = gatt.device.address
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                try {
                    if (!gatt.requestMtu(517)) gatt.discoverServices()
                } catch (_: SecurityException) {
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                try {
                    gatt.close()
                } catch (_: Exception) {
                }
                handler.post {
                    clients.remove(address)
                    clientReady.remove(address)
                    clientQueues.remove(address)
                    clientBusy.remove(address)
                    clientMtu.remove(address)
                    connecting.remove(address)
                    retryAfter[address] = System.currentTimeMillis() + 10_000
                    status(describe())
                }
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            handler.post { clientMtu[gatt.device.address] = mtu }
            try {
                gatt.discoverServices()
            } catch (_: SecurityException) {
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            val characteristic = gatt.getService(SERVICE)?.getCharacteristic(NOTIFY)
            if (characteristic == null) {
                try {
                    gatt.disconnect()
                } catch (_: SecurityException) {
                }
                return
            }
            try {
                gatt.setCharacteristicNotification(characteristic, true)
                val descriptor = characteristic.getDescriptor(CCCD)
                if (descriptor != null) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        gatt.writeDescriptor(descriptor, BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                    } else {
                        @Suppress("DEPRECATION")
                        descriptor.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        @Suppress("DEPRECATION")
                        gatt.writeDescriptor(descriptor)
                    }
                }
            } catch (_: SecurityException) {
            }
        }

        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (descriptor.uuid != CCCD) return
            handler.post {
                connecting.remove(gatt.device.address)
                if (status == BluetoothGatt.GATT_SUCCESS && clients.containsKey(gatt.device.address)) {
                    clientReady.add(gatt.device.address)
                }
                status(describe())
            }
        }

        override fun onCharacteristicWrite(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            handler.post {
                clientBusy.remove(gatt.device.address)
                pumpClient(gatt)
            }
        }

        @Deprecated("Used on Android 12 and earlier")
        override fun onCharacteristicChanged(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
            @Suppress("DEPRECATION")
            val value = characteristic.value
            if (characteristic.uuid == NOTIFY) receiveChunk("client|${gatt.device.address}", value)
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
        ) {
            if (characteristic.uuid == NOTIFY) receiveChunk("client|${gatt.device.address}", value)
        }
    }

    private fun pumpClient(gatt: BluetoothGatt) {
        val address = gatt.device.address
        if (!running || clientBusy.contains(address) || !clientReady.contains(address)) return
        val queue = clientQueues[address] ?: return
        val next = queue.poll() ?: return
        val characteristic = gatt.getService(SERVICE)?.getCharacteristic(WRITE) ?: return
        clientBusy.add(address)
        val started = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                gatt.writeCharacteristic(characteristic, next, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) ==
                    BluetoothStatusCodes.SUCCESS
            } else {
                @Suppress("DEPRECATION")
                characteristic.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                @Suppress("DEPRECATION")
                characteristic.value = next
                @Suppress("DEPRECATION")
                gatt.writeCharacteristic(characteristic)
            }
        } catch (_: SecurityException) {
            false
        }
        if (!started) {
            clientBusy.remove(address)
        }
    }
}
