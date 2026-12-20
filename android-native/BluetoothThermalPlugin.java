package com.mhplay.taquilla;

import android.Manifest;
import android.annotation.SuppressLint;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothSocket;
import android.content.Context;
import android.os.Build;
import android.util.Base64;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.PermissionState;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import java.io.IOException;
import java.io.OutputStream;
import java.util.Set;
import java.util.UUID;

@CapacitorPlugin(
    name = "BluetoothThermal",
    permissions = {
        @Permission(
            alias = "bluetoothConnect",
            strings = { Manifest.permission.BLUETOOTH_CONNECT }
        )
    }
)
public class BluetoothThermalPlugin extends Plugin {
    private static final UUID SPP_UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB");

    private BluetoothAdapter getBluetoothAdapter() {
        Context ctx = getContext();
        if (ctx == null) return null;
        BluetoothManager manager = (BluetoothManager) ctx.getSystemService(Context.BLUETOOTH_SERVICE);
        return manager != null ? manager.getAdapter() : null;
    }

    private boolean hasBluetoothConnectPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true;
        }
        return getPermissionState("bluetoothConnect") == PermissionState.GRANTED;
    }

    @PluginMethod
    public void getPairedDevices(PluginCall call) {
        if (!hasBluetoothConnectPermission()) {
            requestPermissionForAlias("bluetoothConnect", call, "pairedDevicesPermsCallback");
            return;
        }
        listPairedDevices(call);
    }

    @PermissionCallback
    private void pairedDevicesPermsCallback(PluginCall call) {
        if (!hasBluetoothConnectPermission()) {
            call.reject("Permiso Bluetooth denegado. Habilita 'Dispositivos cercanos' en los ajustes de la app.");
            return;
        }
        listPairedDevices(call);
    }

    @SuppressLint("MissingPermission")
    private void listPairedDevices(PluginCall call) {
        BluetoothAdapter adapter = getBluetoothAdapter();
        if (adapter == null) {
            call.reject("Este equipo no dispone de adaptador Bluetooth.");
            return;
        }
        if (!adapter.isEnabled()) {
            call.reject("Bluetooth está apagado. Enciéndelo e intenta nuevamente.");
            return;
        }
        try {
            Set<BluetoothDevice> bonded = adapter.getBondedDevices();
            JSArray devices = new JSArray();
            if (bonded != null) {
                for (BluetoothDevice device : bonded) {
                    JSObject item = new JSObject();
                    String name = device.getName();
                    item.put("name", name != null && !name.isEmpty() ? name : device.getAddress());
                    item.put("address", device.getAddress());
                    item.put("bonded", true);
                    devices.put(item);
                }
            }
            JSObject result = new JSObject();
            result.put("devices", devices);
            call.resolve(result);
        } catch (Exception e) {
            call.reject("No se pudieron leer las impresoras emparejadas: " + e.getMessage());
        }
    }

    @PluginMethod
    public void testConnection(PluginCall call) {
        if (!hasBluetoothConnectPermission()) {
            requestPermissionForAlias("bluetoothConnect", call, "testConnectionPermsCallback");
            return;
        }
        runTestConnection(call);
    }

    @PermissionCallback
    private void testConnectionPermsCallback(PluginCall call) {
        if (!hasBluetoothConnectPermission()) {
            call.reject("Permiso Bluetooth denegado. Habilita 'Dispositivos cercanos' en los ajustes de la app.");
            return;
        }
        runTestConnection(call);
    }

    @SuppressLint("MissingPermission")
    private void runTestConnection(PluginCall call) {
        String address = call.getString("address", "").trim();
        if (address.isEmpty()) {
            call.reject("Selecciona una impresora Bluetooth primero.");
            return;
        }
        new Thread(() -> {
            BluetoothSocket socket = null;
            try {
                BluetoothAdapter adapter = getBluetoothAdapter();
                if (adapter == null || !adapter.isEnabled()) {
                    call.reject("Bluetooth no está disponible o está apagado.");
                    return;
                }
                BluetoothDevice device = adapter.getRemoteDevice(address);
                adapter.cancelDiscovery();
                socket = device.createRfcommSocketToServiceRecord(SPP_UUID);
                socket.connect();

                JSObject res = new JSObject();
                res.put("ok", true);
                String devName = device.getName();
                res.put("name", devName != null && !devName.isEmpty() ? devName : address);
                call.resolve(res);
            } catch (Exception e) {
                call.reject("No se pudo conectar con la impresora: " + e.getMessage());
            } finally {
                if (socket != null) {
                    try {
                        socket.close();
                    } catch (IOException ignored) {
                    }
                }
            }
        }).start();
    }

    @PluginMethod
    public void printBase64(PluginCall call) {
        if (!hasBluetoothConnectPermission()) {
            requestPermissionForAlias("bluetoothConnect", call, "printBase64PermsCallback");
            return;
        }
        runPrintBase64(call);
    }

    @PermissionCallback
    private void printBase64PermsCallback(PluginCall call) {
        if (!hasBluetoothConnectPermission()) {
            call.reject("Permiso Bluetooth denegado. Habilita 'Dispositivos cercanos' en los ajustes de la app.");
            return;
        }
        runPrintBase64(call);
    }

    @SuppressLint("MissingPermission")
    private void runPrintBase64(PluginCall call) {
        String address = call.getString("address", "").trim();
        String base64Data = call.getString("data", "");
        if (address.isEmpty()) {
            call.reject("No hay impresora Bluetooth seleccionada.");
            return;
        }
        if (base64Data.isEmpty()) {
            call.reject("No hay datos de ticket para imprimir.");
            return;
        }

        byte[] payload;
        try {
            payload = Base64.decode(base64Data, Base64.DEFAULT);
        } catch (IllegalArgumentException e) {
            call.reject("Datos ESC/POS inválidos.");
            return;
        }

        new Thread(() -> {
            BluetoothSocket socket = null;
            OutputStream out = null;
            try {
                BluetoothAdapter adapter = getBluetoothAdapter();
                if (adapter == null || !adapter.isEnabled()) {
                    call.reject("Bluetooth no está disponible o está apagado.");
                    return;
                }
                BluetoothDevice device = adapter.getRemoteDevice(address);
                adapter.cancelDiscovery();
                socket = device.createRfcommSocketToServiceRecord(SPP_UUID);
                socket.connect();

                out = socket.getOutputStream();
                out.write(payload);
                out.flush();
                Thread.sleep(250);

                JSObject res = new JSObject();
                res.put("ok", true);
                res.put("bytesWritten", payload.length);
                call.resolve(res);
            } catch (Exception e) {
                call.reject("Error al imprimir por Bluetooth: " + e.getMessage());
            } finally {
                if (out != null) {
                    try {
                        out.close();
                    } catch (IOException ignored) {
                    }
                }
                if (socket != null) {
                    try {
                        socket.close();
                    } catch (IOException ignored) {
                    }
                }
            }
        }).start();
    }
}
