package com.kursconverter.app

import android.app.admin.DeviceAdminReceiver

/**
 * Optional Device Admin / Device Owner receiver that enables genuine system-level
 * application hiding via [android.app.admin.DevicePolicyManager.setApplicationHidden]
 * without requiring root access.
 */
class VaultDeviceAdminReceiver : DeviceAdminReceiver()
